MODULE KernelThreads;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, KernelStacks, F := KernelFutexes, M := KernelMutexes,
	S := KernelSignals, Sys := LinuxAMD64Syscalls;

TYPE Body* = PROCEDURE(arg: ADDRESS);
	StackVisitor* = PROCEDURE(arg,bottom,top: ADDRESS);
	PausedVisitor* = PROCEDURE(arg,bottom,top: ADDRESS; CONST regs: S.Registers);
	ThreadRoot* = PROCEDURE(arg,descriptor,workerArg: ADDRESS);
	PausedAction* = PROCEDURE(arg: ADDRESS);
	Thread* = RECORD
		stack,signalStack: KernelStacks.Stack;
		tid: SIGNED32; (* naturally aligned futex word, also written by Linux *)
		next: ThreadPtr;
		body: Body; arg: ADDRESS; active: BOOLEAN;
		setup,phase: SIGNED32; regs: S.Registers;
	END;
	ThreadPtr = POINTER {UNSAFE, UNTRACED} TO Thread;

CONST ArchPrctl = 158; GetFS = 1003H; GetTid = 186; GetPid = 39;
	Idle = 0; Requested = 1; Parked = 2; Released = 3;
	SettingUp = 1; SignalStackBytes = 64*1024;

VAR registry: ThreadPtr; registryLock: M.Mutex; pauseEnabled: BOOLEAN;

PROCEDURE LockRegistry;
BEGIN IF M.Lock(registryLock) # 0 THEN HALT(104) END END LockRegistry;

PROCEDURE UnlockRegistry;
BEGIN IF M.Unlock(registryLock) # 0 THEN HALT(104) END END UnlockRegistry;

(* Two paths return from clone with different stacks. Only the parent may use
   Fox's normal epilogue. The child takes its procedure and its one Oberon
   stack argument from the new stack, without touching the parent's frame. *)
PROCEDURE Clone(top: ADDRESS; VAR tid: SIGNED32; body: Body; arg,self: ADDRESS): SIGNED64;
CODE
	MOV RSI, [RBP + top]
	SUB RSI, 16
	MOV RAX, [RBP + body]
	MOV [RSI], RAX
	MOV RAX, [RBP + arg]
	MOV [RSI + 8], RAX
	MOV RDX, [RBP + tid]       ; CLONE_PARENT_SETTID
	MOV R10, RDX                ; CLONE_CHILD_CLEARTID
	MOV R8, [RBP + self]        ; CLONE_SETTLS (child FS base)
	MOV EDI, 3D0F00H            ; existing shared-thread flags plus SETTLS
	MOV EAX, 56
	SYSCALL
	TEST RAX, RAX
	JNZ parent
	XOR EBP, EBP
	POP RAX                     ; arg is now at the top of the stack
	CALL RAX
	XOR EDI, EDI
	MOV EAX, 60                 ; exit this thread
	SYSCALL
	UD2
parent:
END Clone;

(* This backend owns FS on freestanding workers. The Linux entry thread
   starts with FS = 0. Never use this backend in a libc-hosted runtime. *)
PROCEDURE Current(): ADDRESS;
VAR base: ADDRESS;
BEGIN
	IF Sys.Call3(ArchPrctl,GetFS,ADDRESS OF base,0) # 0 THEN RETURN 0 END;
	RETURN base
END Current;

PROCEDURE CurrentID*(): SIGNED64;
BEGIN RETURN Sys.Call0(GetTid) END CurrentID;

(* Copy only bounds, not the owning descriptor. The entry thread has no
   allocated worker stack; report FALSE and zero bounds there. *)
PROCEDURE CurrentStack*(VAR bottom,top: ADDRESS): BOOLEAN;
VAR worker: ThreadPtr;
BEGIN
	worker := SYSTEM.VAL(ThreadPtr,Current());
	IF worker = NIL THEN bottom := 0; top := 0; RETURN FALSE END;
	bottom := worker.stack.bottom; top := worker.stack.top; RETURN TRUE
END CurrentStack;

(* Visit mapped worker stacks, including exited workers not yet joined.
   Bounds stay mapped only during the call. This is not a suspension API:
   the callback must not read live stack contents or take locks. *)
PROCEDURE VisitStacks*(visit: StackVisitor; arg: ADDRESS);
VAR worker: ThreadPtr;
BEGIN
	IF visit = NIL THEN RETURN END;
	LockRegistry;
	worker := registry;
	WHILE worker # NIL DO
		visit(arg,worker.stack.bottom,worker.stack.top);
		worker := worker.next
	END;
	UnlockRegistry
END VisitStacks;

(* Retire while holding the same lock used to target live workers. This
   closes the exit/TID-reuse window before Linux clears the futex word. *)
PROCEDURE RunWorker(self: ADDRESS);
VAR worker: ThreadPtr; result: SIGNED64;
BEGIN
	worker := SYSTEM.VAL(ThreadPtr,self);
	IF worker.signalStack.top # 0 THEN
		result := S.UseAlternateStack(worker.signalStack.bottom,worker.signalStack.top);
		Publish(worker.setup,SettingUp,SIGNED32(result));
		IF result # 0 THEN RETURN END
	END;
	worker.body(worker.arg);
	LockRegistry;
	worker.active := FALSE; worker.body := NIL; worker.arg := 0;
	UnlockRegistry
END RunWorker;

PROCEDURE AwaitSetup(VAR setup: SIGNED32): SIGNED64;
VAR status: SIGNED32;
BEGIN
	LOOP
		status := LoadWord(setup); IF status # SettingUp THEN RETURN status END;
		IF F.Wait(setup,SettingUp) # 0 THEN HALT(108) END
	END
END AwaitSetup;

(* Release the ordinary stack last so Join can retry if either unmap fails. *)
PROCEDURE ReleaseStacks(VAR thread: Thread): SIGNED64;
VAR result: SIGNED64;
BEGIN
	result := KernelStacks.Release(thread.signalStack);
	IF result = 0 THEN result := KernelStacks.Release(thread.stack) END;
	RETURN result
END ReleaseStacks;

(* Single owner. Start with a zeroed descriptor; its address and arg's storage
   must remain valid until Join succeeds. A freestanding body must return
   through the wrapper, not exit via a syscall. *)
PROCEDURE Start*(VAR thread: Thread; bytes: SIGNED64; body: Body; arg: ADDRESS): SIGNED64;
VAR result, child, cleanup: SIGNED64;
BEGIN
	IF body = NIL THEN RETURN -22 END;
	result := KernelStacks.Allocate(thread.stack, bytes);
	IF result # 0 THEN RETURN result END;
	LockRegistry;
	IF pauseEnabled THEN
		result := KernelStacks.Allocate(thread.signalStack,SignalStackBytes);
		IF result # 0 THEN
			UnlockRegistry;
			cleanup := ReleaseStacks(thread); IF cleanup # 0 THEN RETURN cleanup END;
			RETURN result
		END;
		thread.setup := SettingUp
	END;
	thread.body := body; thread.arg := arg; thread.active := TRUE; thread.phase := Idle;
	child := Clone(thread.stack.top, thread.tid, RunWorker, ADDRESS OF thread, ADDRESS OF thread);
	IF child < 0 THEN result := child
	ELSIF pauseEnabled THEN result := AwaitSetup(thread.setup)
	ELSE result := 0
	END;
	IF result = 0 THEN
		thread.next := registry; registry := SYSTEM.VAL(ThreadPtr,ADDRESS OF thread)
	ELSE
		thread.active := FALSE; thread.body := NIL; thread.arg := 0
	END;
	UnlockRegistry;
	IF result # 0 THEN
		IF child >= 0 THEN cleanup := WaitExit(thread); IF cleanup # 0 THEN RETURN cleanup END END;
		cleanup := ReleaseStacks(thread);
		IF cleanup # 0 THEN RETURN cleanup END;
		RETURN result
	END;
	RETURN 0
END Start;

(* An aligned x86 load has acquire ordering. Reload after every futex wait,
   including interruptions and a clear between the load and the wait. *)
PROCEDURE LoadWord(VAR word: SIGNED32): SIGNED32;
CODE
	MOV RDX, [RBP + word]
	MOV EAX, [RDX]
END LoadWord;

PROCEDURE WaitFor(VAR word: SIGNED32; wanted: SIGNED32);
VAR value: SIGNED32;
BEGIN
	LOOP
		value := LoadWord(word); IF value = wanted THEN RETURN END;
		IF F.Wait(word,value) # 0 THEN HALT(108) END
	END
END WaitFor;

PROCEDURE Publish(VAR phase: SIGNED32; before,after: SIGNED32);
BEGIN
	IF F.Exchange(phase,after) # before THEN HALT(108) END;
	IF F.WakeOne(phase) # 0 THEN HALT(108) END
END Publish;

(* Never take a lock here: the interrupted worker may own it. The signal
   stays masked in this handler until Linux restores the saved context. *)
PROCEDURE {C} OnPause(signal: SIGNED32; info, context: ADDRESS);
VAR worker: ThreadPtr; here: ADDRESS;
BEGIN
	worker := SYSTEM.VAL(ThreadPtr,Current());
	IF (worker = NIL) OR (LoadWord(worker.phase) # Requested) THEN RETURN END;
	here := ADDRESS OF worker;
	IF (here < worker.signalStack.bottom) OR (here >= worker.signalStack.top) THEN HALT(108) END;
	S.ReadRegisters(context,worker.regs);
	Publish(worker.phase,Requested,Parked);
	WaitFor(worker.phase,Released);
	Publish(worker.phase,Released,Idle)
END OnPause;

(* Entry thread only, before starting workers. SIGUSR2 is reserved until
   process exit. Workers inherit its unblocked state and must not mask it. *)
PROCEDURE EnablePause*(): SIGNED64;
VAR result: SIGNED64;
BEGIN
	IF Current() # 0 THEN RETURN -35 END;
	LockRegistry;
	IF pauseEnabled THEN result := 0
	ELSIF registry # NIL THEN result := -16
	ELSE
		result := S.InstallOnStack(S.User2,OnPause);
		IF result = 0 THEN result := S.Unblock(S.User2) END;
		pauseEnabled := result = 0
	END;
	UnlockRegistry; RETURN result
END EnablePause;

(* Entry thread only. With all active workers parked, first visit thread
   descriptor and callback roots (even for exited but unjoined threads),
   then active stacks/registers, then run finish, even if there are no workers.
   Callbacks must not acquire locks, allocate, wait for workers, or keep
   borrowed addresses. Failure runs no callbacks and resumes any parked workers. *)
PROCEDURE PauseAndRun*(root: ThreadRoot; visit: PausedVisitor; finish: PausedAction; arg: ADDRESS): SIGNED64;
VAR worker: ThreadPtr; pid,result: SIGNED64; tid: SIGNED32;
BEGIN
	IF Current() # 0 THEN RETURN -35 END;
	LockRegistry;
	IF ~pauseEnabled THEN UnlockRegistry; RETURN -38 END;
	pid := Sys.Call0(GetPid); result := 0; worker := registry;
	WHILE (worker # NIL) & (result = 0) DO
		IF worker.active THEN
			tid := LoadWord(worker.tid);
			IF tid = 0 THEN result := -3
			ELSE
				IF F.Exchange(worker.phase,Requested) # Idle THEN HALT(108) END;
				result := S.Send(pid,tid,S.User2);
				IF result # 0 THEN
					IF F.Exchange(worker.phase,Idle) # Requested THEN HALT(108) END
				ELSE
					WaitFor(worker.phase,Parked);
					IF (worker.regs.sp < worker.stack.bottom) OR (worker.regs.sp > worker.stack.top) THEN result := -14 END
				END
			END
		END;
		worker := worker.next
	END;
	IF result = 0 THEN
		worker := registry;
		WHILE worker # NIL DO
			IF root # NIL THEN root(arg,SYSTEM.VAL(ADDRESS,worker),worker.arg) END;
			IF worker.active & (visit # NIL) THEN visit(arg,worker.stack.bottom,worker.stack.top,worker.regs) END;
			worker := worker.next
		END;
		IF finish # NIL THEN finish(arg) END
	END;
	worker := registry;
	WHILE worker # NIL DO
		IF LoadWord(worker.phase) = Parked THEN
			Publish(worker.phase,Parked,Released);
			WaitFor(worker.phase,Idle)
		END;
		worker := worker.next
	END;
	UnlockRegistry; RETURN result
END PauseAndRun;

PROCEDURE PauseWorkers*(visit: PausedVisitor; arg: ADDRESS): SIGNED64;
BEGIN
	IF visit = NIL THEN RETURN -22 END;
	RETURN PauseAndRun(NIL,visit,NIL,arg)
END PauseWorkers;

(* Caller holds registryLock. The descriptor outlives the stack mapping. *)
PROCEDURE Unlink(VAR thread: Thread);
VAR target, worker: ThreadPtr;
BEGIN
	target := SYSTEM.VAL(ThreadPtr,ADDRESS OF thread);
	IF registry = target THEN registry := thread.next
	ELSE
		worker := registry;
		WHILE (worker # NIL) & (worker.next # target) DO worker := worker.next END;
		IF worker = NIL THEN HALT(104) END;
		worker.next := thread.next
	END;
	thread.next := NIL
END Unlink;

PROCEDURE WaitExit(VAR thread: Thread): SIGNED64;
VAR tid: SIGNED32; result: SIGNED64;
BEGIN
	LOOP
		tid := LoadWord(thread.tid);
		IF tid = 0 THEN RETURN 0 END;
		(* Linux wakes a shared FUTEX_WAIT, not FUTEX_WAIT_PRIVATE, on exit. *)
		result := Sys.Call6(202, ADDRESS OF thread.tid, 0, tid, 0, 0, 0);
		IF (result # 0) & (result # -4) & (result # -11) THEN RETURN result END
	END
END WaitExit;

PROCEDURE Join*(VAR thread: Thread): SIGNED64;
VAR result: SIGNED64;
BEGIN
	IF thread.stack.top = 0 THEN RETURN -22 END;
	IF Current() = ADDRESS OF thread THEN RETURN -35 END; (* EDEADLK *)
	result := WaitExit(thread); IF result # 0 THEN RETURN result END;
	LockRegistry;
	result := ReleaseStacks(thread);
	IF result = 0 THEN Unlink(thread) END;
	UnlockRegistry;
	RETURN result
END Join;

END KernelThreads.

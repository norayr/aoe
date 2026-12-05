MODULE KernelThreads;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, KernelStacks, M := KernelMutexes, Sys := LinuxAMD64Syscalls;

TYPE Body* = PROCEDURE(arg: ADDRESS);
	StackVisitor* = PROCEDURE(arg,bottom,top: ADDRESS);
	Thread* = RECORD
		stack: KernelStacks.Stack;
		tid: SIGNED32; (* naturally aligned futex word, also written by Linux *)
		next: ThreadPtr;
	END;
	ThreadPtr = POINTER {UNSAFE, UNTRACED} TO Thread;

CONST ArchPrctl = 158; GetFS = 1003H; GetTid = 186;

VAR registry: ThreadPtr; registryLock: M.Mutex;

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
   the callback must not read live stack contents or reenter the registry. *)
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

(* Single owner. Start with a zeroed descriptor; its address and arg's storage
   must remain valid until Join succeeds. Use only freestanding thread bodies. *)
PROCEDURE Start*(VAR thread: Thread; bytes: SIGNED64; body: Body; arg: ADDRESS): SIGNED64;
VAR result, cleanup: SIGNED64;
BEGIN
	IF body = NIL THEN RETURN -22 END;
	result := KernelStacks.Allocate(thread.stack, bytes);
	IF result # 0 THEN RETURN result END;
	LockRegistry;
	result := Clone(thread.stack.top, thread.tid, body, arg, ADDRESS OF thread);
	IF result >= 0 THEN
		thread.next := registry; registry := SYSTEM.VAL(ThreadPtr,ADDRESS OF thread)
	END;
	UnlockRegistry;
	IF result < 0 THEN
		cleanup := KernelStacks.Release(thread.stack);
		IF cleanup # 0 THEN RETURN cleanup END;
		RETURN result
	END;
	RETURN 0
END Start;

(* An aligned x86 load has acquire ordering. Reload after every futex wait,
   including interruptions and a clear between the load and the wait. *)
PROCEDURE LoadTid(VAR word: SIGNED32): SIGNED32;
CODE
	MOV RDX, [RBP + word]
	MOV EAX, [RDX]
END LoadTid;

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

PROCEDURE Join*(VAR thread: Thread): SIGNED64;
VAR tid: SIGNED32; result: SIGNED64;
BEGIN
	IF thread.stack.top = 0 THEN RETURN -22 END;
	IF Current() = ADDRESS OF thread THEN RETURN -35 END; (* EDEADLK *)
	LOOP
		tid := LoadTid(thread.tid);
		IF tid = 0 THEN EXIT END;
		(* Linux wakes a shared FUTEX_WAIT, not FUTEX_WAIT_PRIVATE, on exit. *)
		result := Sys.Call6(202, ADDRESS OF thread.tid, 0, tid, 0, 0, 0);
		IF (result # 0) & (result # -4) & (result # -11) THEN RETURN result END
	END;
	LockRegistry;
	result := KernelStacks.Release(thread.stack);
	IF result = 0 THEN Unlink(thread) END;
	UnlockRegistry;
	RETURN result
END Join;

END KernelThreads.

MODULE KernelThreads;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, KernelStacks, Sys := LinuxAMD64Syscalls;

TYPE Body* = PROCEDURE(arg: ADDRESS);
	Thread* = RECORD
		stack: KernelStacks.Stack;
		tid: SIGNED32; (* naturally aligned futex word, also written by Linux *)
	END;

(* Two paths return from clone with different stacks. Only the parent may use
   Fox's normal epilogue. The child takes its procedure and its one Oberon
   stack argument from the new stack, without touching the parent's frame. *)
PROCEDURE Clone(top: ADDRESS; VAR tid: SIGNED32; body: Body; arg: ADDRESS): SIGNED64;
CODE
	MOV RSI, [RBP + top]
	SUB RSI, 16
	MOV RAX, [RBP + body]
	MOV [RSI], RAX
	MOV RAX, [RBP + arg]
	MOV [RSI + 8], RAX
	MOV RDX, [RBP + tid]       ; CLONE_PARENT_SETTID
	MOV R10, RDX                ; CLONE_CHILD_CLEARTID
	XOR R8D, R8D
	MOV EDI, 350F00H            ; VM|FS|FILES|SIGHAND|THREAD|SYSVSEM|PARENT_SETTID|CHILD_CLEARTID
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

(* Single owner. Start with a zeroed descriptor; its address and arg's storage
   must remain valid until Join succeeds. Use only freestanding thread bodies. *)
PROCEDURE Start*(VAR thread: Thread; bytes: SIGNED64; body: Body; arg: ADDRESS): SIGNED64;
VAR result, cleanup: SIGNED64;
BEGIN
	IF body = NIL THEN RETURN -22 END;
	result := KernelStacks.Allocate(thread.stack, bytes);
	IF result # 0 THEN RETURN result END;
	result := Clone(thread.stack.top, thread.tid, body, arg);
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

PROCEDURE Join*(VAR thread: Thread): SIGNED64;
VAR tid: SIGNED32; result: SIGNED64;
BEGIN
	IF thread.stack.top = 0 THEN RETURN -22 END;
	LOOP
		tid := LoadTid(thread.tid);
		IF tid = 0 THEN EXIT END;
		(* Linux wakes a shared FUTEX_WAIT, not FUTEX_WAIT_PRIVATE, on exit. *)
		result := Sys.Call6(202, ADDRESS OF thread.tid, 0, tid, 0, 0, 0);
		IF (result # 0) & (result # -4) & (result # -11) THEN RETURN result END
	END;
	RETURN KernelStacks.Release(thread.stack)
END Join;

END KernelThreads.

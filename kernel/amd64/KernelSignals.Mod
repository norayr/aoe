MODULE KernelSignals;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Sys := LinuxAMD64Syscalls;

CONST User1* = 10; User2* = 12;
	RtSigaction = 13; RtSigprocmask = 14; Sigaltstack = 131; Tgkill = 234;
	SigInfo = 4; SigRestorer = 04000000H; SigOnStack = 08000000H; SigRestart = 10000000H; SigUnblock = 1;
	MachineContextOffset = 40;

TYPE Handler* = PROCEDURE {C} (signal: SIGNED32; info, context: ADDRESS);
	Action = RECORD handler: Handler; flags,restorer,mask: SIGNED64 END;
	AltStack = RECORD start: ADDRESS; flags,padding: SIGNED32; bytes: SIGNED64 END;
	Trampoline = PROCEDURE;
	(* Linux amd64 ucontext's sigcontext_64 prefix. See Linux UAPI asm/sigcontext.h
	   and the amd64 McontextDesc in A2's source/Linux.Unix.Mod. *)
	Registers* = RECORD
		r8*,r9*,r10*,r11*,r12*,r13*,r14*,r15*,di*,si*,bp*,bx*,dx*,ax*,cx*,sp*,pc*: ADDRESS
	END;

(* Linux reaches this address via the handler's RET. Preserve the exact RSP
   expected by rt_sigreturn; there is no Fox activation frame. *)
PROCEDURE {PLAIN} Restore;
CODE
	MOV EAX, 15
	SYSCALL
	UD2
END Restore;

PROCEDURE SetAction(signal: SIGNED32; handler: Handler; extraFlags: SIGNED64): SIGNED64;
VAR action: Action; restorer: Trampoline;
BEGIN
	IF handler = NIL THEN RETURN -22 END;
	restorer := Restore;
	action.handler := handler; action.flags := SigInfo+SigRestorer+SigRestart+extraFlags;
	action.restorer := SYSTEM.VAL(ADDRESS,restorer); action.mask := 0;
	RETURN Sys.Call6(RtSigaction,signal,ADDRESS OF action,0,SIZEOF(SIGNED64),0,0)
END SetAction;

(* Installs a process-wide SA_SIGINFO handler for a signal owned by the caller.
   A handler borrows info/context and must be async-signal-safe. *)
PROCEDURE Install*(signal: SIGNED32; handler: Handler): SIGNED64;
BEGIN RETURN SetAction(signal,handler,0) END Install;

PROCEDURE InstallOnStack*(signal: SIGNED32; handler: Handler): SIGNED64;
BEGIN RETURN SetAction(signal,handler,SigOnStack) END InstallOnStack;

(* Set this thread's alternate signal stack. Keep it mapped while signals
   may use it. Ownership of the mapping stays with the caller. *)
PROCEDURE UseAlternateStack*(bottom,top: ADDRESS): SIGNED64;
VAR stack: AltStack;
BEGIN
	IF (bottom <= 0) OR (top <= bottom) THEN RETURN -22 END;
	stack.start := bottom; stack.bytes := top-bottom; stack.flags := 0; stack.padding := 0;
	RETURN Sys.Call3(Sigaltstack,ADDRESS OF stack,0,0)
END UseAlternateStack;

PROCEDURE Unblock*(signal: SIGNED32): SIGNED64;
VAR mask: SIGNED64;
BEGIN
	IF (signal < 1) OR (signal > 64) THEN RETURN -22 END;
	mask := LSH(SIGNED64(1),signal-1);
	RETURN Sys.Call6(RtSigprocmask,SigUnblock,ADDRESS OF mask,0,SIZEOF(SIGNED64),0,0)
END Unblock;

PROCEDURE Send*(pid,tid: SIGNED64; signal: SIGNED32): SIGNED64;
BEGIN RETURN Sys.Call3(Tgkill,pid,tid,signal) END Send;

PROCEDURE ReadRegisters*(context: ADDRESS; VAR regs: Registers);
BEGIN SYSTEM.MOVE(context+MachineContextOffset,ADDRESS OF regs,SIZEOF(Registers)) END ReadRegisters;

END KernelSignals.

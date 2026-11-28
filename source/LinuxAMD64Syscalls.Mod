MODULE LinuxAMD64Syscalls; (** Raw Linux x86-64 system calls. *)
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM;

(* This is an experimental building block, not a replacement runtime. Arguments
   and results are machine words; errors are returned as negative Linux errno
   values, not through libc's thread-local errno. Callers must supply the
   correct kernel ABI types, addresses and lifetimes. SYSCALL clobbers RCX and
   R11. The six-argument form uses R10 rather than RCX for argument four. *)

PROCEDURE Call0*(number: SIGNED64): SIGNED64;
CODE
	MOV RAX, [RBP + number]
	SYSCALL
END Call0;

PROCEDURE Call3*(number, a1, a2, a3: SIGNED64): SIGNED64;
CODE
	MOV RAX, [RBP + number]
	MOV RDI, [RBP + a1]
	MOV RSI, [RBP + a2]
	MOV RDX, [RBP + a3]
	SYSCALL
END Call3;

PROCEDURE Call6*(number, a1, a2, a3, a4, a5, a6: SIGNED64): SIGNED64;
CODE
	MOV RAX, [RBP + number]
	MOV RDI, [RBP + a1]
	MOV RSI, [RBP + a2]
	MOV RDX, [RBP + a3]
	MOV R10, [RBP + a4]
	MOV R8, [RBP + a5]
	MOV R9, [RBP + a6]
	SYSCALL
END Call6;

PROCEDURE ExitThread*(status: SIGNED64);
CODE
	MOV RDI, [RBP + status]
	MOV EAX, 60
	SYSCALL
	UD2
END ExitThread;

END LinuxAMD64Syscalls.

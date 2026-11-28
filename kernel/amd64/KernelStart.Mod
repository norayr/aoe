MODULE KernelStart;
(* SPDX-License-Identifier: GPL-3.0-only *)
(* ELF opening based on Linux.Glue.Mod, Copyright (c) Felix Friedrich,
   ETH Zürich. See license.txt for the upstream terms. *)

IMPORT SYSTEM, KernelMain;

CONST Base = 08048000H; (* Linker.Link -p=Linux64 displacement *)
VAR imageEnd: RECORD END; (* zero-size marker; link KernelStart last *)

PROCEDURE {OPENING} Header;
CODE
	DB 07FH, 'ELF', 2, 1, 1, 0
	DD 0, 0
	DW 2, 62                    ; executable, x86-64
	DD 1
	DQ entry + Base, phdr, 0
	DD 0
	DW phdr, 38H, 2, 0, 0, 0
phdr:
	DD 1, 5                     ; PT_LOAD, read/execute; no mutable globals
	DQ 0, Base, Base
	DQ @imageEnd - Base, @imageEnd - Base, 1000H
	DD 6474E551H, 6             ; PT_GNU_STACK, read/write
	DQ 0, 0, 0, 0, 0, 10H
entry:
END Header;

PROCEDURE Exit(status: SIGNED64);
CODE
	MOV RDI, [RBP + status]
	MOV EAX, 60                 ; Linux amd64 exit
	SYSCALL
END Exit;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED}
	Exit(KernelMain.Run());
END Start;

END KernelStart.

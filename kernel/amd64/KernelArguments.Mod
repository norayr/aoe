MODULE KernelArguments;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM;

VAR count-: SIGNED64; argv: ADDRESS;

(* Link this opening before the application entry. Linux places argc at
   the initial rsp, followed by argv pointers. Capture them before any call. *)
PROCEDURE {OPENING} Capture;
CODE
	MOV RAX, [RSP]
	MOV [count], RAX
	LEA RAX, [RSP + 8]
	MOV [argv], RAX
END Capture;

(* Borrowed address of the original NUL-terminated byte string. Treat it as
   read-only. No concatenation, quote processing or fixed-size copy. *)
PROCEDURE At*(index: SIGNED64): ADDRESS;
VAR text: ADDRESS;
BEGIN
	IF (index < 0) OR (index >= count) THEN RETURN 0 END;
	SYSTEM.GET(argv + index*SIZEOF(ADDRESS), text);
	RETURN text
END At;

END KernelArguments.

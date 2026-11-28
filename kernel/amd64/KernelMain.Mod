MODULE KernelMain;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, LinuxAMD64Syscalls;

VAR newline: CHAR;

PROCEDURE WriteMessage(CONST text: ARRAY OF CHAR): BOOLEAN;
BEGIN
	RETURN LinuxAMD64Syscalls.Call3(1, 1, ADDRESS OF text[0], LEN(text)-1) = LEN(text)-1
END WriteMessage;

PROCEDURE Run*(): SIGNED64;
BEGIN
	IF ~WriteMessage("aoe on the Linux kernel") THEN RETURN 1 END;
	newline := 0AX;
	IF LinuxAMD64Syscalls.Call3(1, 1, ADDRESS OF newline, 1) # 1 THEN RETURN 1 END;
	RETURN 0
END Run;

END KernelMain.

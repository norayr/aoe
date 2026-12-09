MODULE LinkSelection;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Sys := LinuxAMD64Syscalls;

TYPE Instance = OBJECT END Instance;

(* NEW has an implicit fixup to KernelInstances but no IMPORT for it. *)
PROCEDURE Run(): SIGNED64;
VAR instance: Instance;
BEGIN
	NEW(instance);
	IF instance = NIL THEN RETURN 1 END;
	RETURN 0
END Run;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED}
	Sys.ExitThread(Run())
END Start;

END LinkSelection.

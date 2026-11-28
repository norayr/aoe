MODULE ActivityWorkers;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Sys := LinuxAMD64Syscalls;

TYPE Worker* = OBJECT
	VAR value: SIGNED32; tid: SIGNED64; ready, released: BOOLEAN;
	PROCEDURE &Init*(initial: SIGNED32);
	BEGIN value := initial END Init;
	PROCEDURE Release*(): SIGNED64;
	BEGIN {EXCLUSIVE} AWAIT(ready); released := TRUE; RETURN tid END Release;
	PROCEDURE Result*(): SIGNED32;
	BEGIN {EXCLUSIVE} RETURN value END Result;
	BEGIN {ACTIVE, EXCLUSIVE}
		tid := Sys.Call0(186); ready := TRUE;
		AWAIT(released); INC(value)
	END Worker;

END ActivityWorkers.

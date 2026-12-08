MODULE LoadedMonitor;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT KernelIO;

VAR waiting: BOOLEAN; value: SIGNED32;

PROCEDURE Publish;
BEGIN {EXCLUSIVE}
	AWAIT(waiting);
	value := 42
END Publish;

PROCEDURE Read(): SIGNED32;
BEGIN {EXCLUSIVE}
	waiting := TRUE;
	AWAIT(value # 0);
	RETURN value
END Read;

TYPE Worker = OBJECT
BEGIN {ACTIVE}
	Publish
END Worker;

PROCEDURE Run*;
VAR worker: Worker; status: SIGNED64;
BEGIN
	NEW(worker);
	IF Read() = 42 THEN status := KernelIO.WriteLine(1,'loaded module monitor OK') END
END Run;

END LoadedMonitor.

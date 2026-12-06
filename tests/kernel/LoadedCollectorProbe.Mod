MODULE LoadedCollectorProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, C := KernelCollector;

CONST Last = 128*1024;
TYPE Buffer = POINTER TO ARRAY OF CHAR;
VAR live: Buffer;

(* Clear old initializer frames so a stale stack word cannot retain live.
   No heap reference is loaded by Check until after Collect returns. *)
PROCEDURE Scrub;
CODE
	SUB RSP, 4096
	MOV RDI, RSP
	XOR EAX, EAX
	MOV ECX, 512
	CLD
	REP STOSQ
	ADD RSP, 4096
END Scrub;

PROCEDURE Check*(CONST args: Args.List): SIGNED32;
BEGIN
	IF C.Enable() # 0 THEN RETURN 1 END;
	Scrub;
	IF C.Collect() < 0 THEN RETURN 2 END;
	IF (live = NIL) OR (LEN(live^) # Last+1) OR (live[Last] # 'r') THEN RETURN 3 END;
	RETURN 0
END Check;

BEGIN
	NEW(live,Last+1);
	IF live # NIL THEN live[Last] := 'r' END
END LoadedCollectorProbe.

MODULE ImageRootsProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Roots := KernelImageRoots, Sys := LinuxAMD64Syscalls;

TYPE Result = RECORD first,second,other: SIGNED32 END;
	ResultPtr = POINTER {UNSAFE, UNTRACED} TO Result;
	Words = ARRAY 8 OF ADDRESS;

VAR first,second: Words;

PROCEDURE Count(arg,start,limit: ADDRESS);
VAR r: ResultPtr;
BEGIN
	r := SYSTEM.VAL(ResultPtr,arg);
	IF (start = ADDRESS OF first) & (limit-start = SIZEOF(Words)) THEN INC(r.first)
	ELSIF (start = ADDRESS OF second) & (limit-start = SIZEOF(Words)) THEN INC(r.second)
	ELSE INC(r.other)
	END
END Count;

PROCEDURE Matches(a,b: SIGNED32): BOOLEAN;
VAR result: Result;
BEGIN
	result.first := 0; result.second := 0; result.other := 0;
	Roots.Visit(Count,ADDRESS OF result);
	RETURN (result.first = a) & (result.second = b) & (result.other = 0)
END Matches;

PROCEDURE Check(): SIGNED32;
VAR a,b: Roots.Range; x,y: ADDRESS;
BEGIN
	x := ADDRESS OF first; y := ADDRESS OF second;
	IF Roots.Remove(a) OR Roots.Add(a,x,x) OR ~Matches(0,0) THEN RETURN 1 END;
	IF ~Roots.Add(a,x,x+SIZEOF(Words)) OR ~Matches(1,0) THEN RETURN 2 END;
	IF Roots.Add(a,y,y+SIZEOF(Words)) OR ~Matches(1,0) THEN RETURN 3 END;
	IF ~Roots.Add(b,y,y+SIZEOF(Words)) OR ~Matches(1,1) THEN RETURN 4 END;
	IF ~Roots.Remove(a) OR ~Matches(0,1) THEN RETURN 5 END;
	IF Roots.Remove(a) OR ~Roots.Remove(b) OR ~Matches(0,0) THEN RETURN 6 END;
	IF ~Roots.Add(a,x,x+SIZEOF(Words)) OR ~Matches(1,0) OR ~Roots.Remove(a) THEN RETURN 7 END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END ImageRootsProbe.

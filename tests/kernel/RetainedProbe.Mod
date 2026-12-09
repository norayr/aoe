MODULE RetainedProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Roots := KernelImageRoots, C := KernelCollector,
	Names := KernelCommandNames, Loader := KernelSymbolCheck, Paths := KernelObjectPaths, Sys := LinuxAMD64Syscalls;

VAR ranges: SIGNED32;

PROCEDURE Count(arg,first,limit: ADDRESS);
BEGIN INC(ranges) END Count;

PROCEDURE Ranges(expected: SIGNED32): BOOLEAN;
BEGIN ranges := 0; Roots.Visit(Count,0); RETURN ranges = expected END Ranges;

PROCEDURE Run(): SIGNED32;
VAR session: Loader.Session; args,empty: Args.List; word: ARRAY 1 OF ADDRESS;
	value: ARRAY 8 OF CHAR;
	PROCEDURE Call(CONST name: ARRAY OF CHAR; CONST operands: Args.List): SIGNED64;
	VAR target: Names.Target;
	BEGIN
		IF ~Names.Parse(ADDRESS OF name[0],target) THEN RETURN -1 END;
		RETURN Loader.DispatchSession(session,target,operands)
	END Call;
BEGIN
	Paths.Init; Args.Slice(-1,empty); word[0] := ADDRESS OF value[0]; Args.FromWords(word,1,args);
	IF (C.Enable() # 0) OR ~Ranges(0) THEN RETURN 1 END;
	(* A failed context write-in must not publish the new group, whose
	   initializer's worker could not finish without the first command. *)
	value[0] := 22X; value[1] := 27X; value[2] := 0X;
	IF (Call('MappedCounter.Expect',args) # 1) OR ~Ranges(0) THEN RETURN 2 END;
	value := '42';
	IF (Call('MappedCounter.Next',args) # 41) OR ~Ranges(1) THEN RETURN 3 END;
	IF (Call('MappedSeed.Read',empty) # 40) OR ~Ranges(1) THEN RETURN 4 END;
	IF Args.Matches(Args.At(1),'mismatch') THEN
		IF (Call('MappedMismatch.Check',empty) # 1) OR ~Ranges(1) THEN RETURN 13 END
	END;
	(* Two different commands in separate images, one initialized copy of
	   MappedSeed. The peer also starts a worker in the earlier image. *)
	IF (Call('MappedPeer.Bump',empty) # 0) OR ~Ranges(2) THEN RETURN 5 END;
	IF (Call('MappedSeed.Read',empty) # 41) OR (C.Collect() < 0) THEN RETURN 6 END;
	IF (Call('MappedCounter.Increment',empty) # 0) OR (Call('MappedCounter.Expect',args) # 0) THEN RETURN 7 END;
	IF (Call('MappedCounter.Add',empty) # 1) OR ~Ranges(2) THEN RETURN 8 END;
	IF ~Loader.CloseSession(session) OR ~Loader.CloseSession(session) OR ~Ranges(0) OR (C.Collect() < 0) THEN RETURN 9 END;
	IF (Call('MappedSeed.Read',empty) # 40) OR ~Ranges(1) THEN RETURN 10 END;
	IF (Call('MappedCounter.Next',args) # 41) OR ~Ranges(2) THEN RETURN 11 END;
	IF ~Loader.CloseSession(session) OR ~Ranges(0) THEN RETURN 12 END;
	RETURN 0
END Run;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Run()) END Start;

END RetainedProbe.

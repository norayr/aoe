MODULE MappingProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, I := KernelRawImages, Roots := KernelImageRoots, C := KernelCollector,
	Names := KernelCommandNames, Loader := KernelSymbolCheck, Paths := KernelObjectPaths, Sys := LinuxAMD64Syscalls;

VAR ranges: SIGNED32;

PROCEDURE Count(arg,first,limit: ADDRESS);
BEGIN INC(ranges) END Count;

PROCEDURE RangeCount(expected: SIGNED32): BOOLEAN;
BEGIN ranges := 0; Roots.Visit(Count,0); RETURN ranges = expected END RangeCount;

PROCEDURE Run(): SIGNED32;
VAR one,two: I.Mapping; target: Names.Target; args,empty: Args.List; word: ARRAY 1 OF ADDRESS;
	name: ARRAY 32 OF CHAR; next: ARRAY 8 OF CHAR; status: SIGNED32;
BEGIN
	Paths.Init; name := 'MappedCounter.Next'; next := 'next'; word[0] := ADDRESS OF next[0];
	Args.FromWords(word,1,args); Args.Slice(-1,empty);
	IF ~Names.Parse(ADDRESS OF name[0],target) OR (C.Enable() # 0) OR ~RangeCount(0) THEN RETURN 1 END;
	(* Binding is inert: the worker waits for the command, so draining it
	   during binding (or before that command) cannot finish. *)
	IF (Loader.Bind(target,one) # 0) OR ~RangeCount(1) THEN RETURN 2 END;
	IF (Loader.Bind(target,two) # 0) OR ~RangeCount(2) THEN RETURN 3 END;
	IF ~I.Invoke(one,args,status) OR (status # 41) THEN RETURN 4 END;
	IF ~I.Invoke(two,args,status) OR (status # 41) THEN RETURN 5 END;
	IF (C.Collect() < 0) OR ~RangeCount(2) THEN RETURN 6 END;
	IF ~I.Invoke(one,empty,status) OR (status # 1) THEN RETURN 7 END;
	IF ~I.Invoke(one,args,status) OR (status # 42) THEN RETURN 8 END;
	IF Args.CurrentItem(0) # 0 THEN RETURN 9 END;
	IF ~I.Close(one) OR ~I.Close(one) OR I.Invoke(one,args,status) OR ~RangeCount(1) THEN RETURN 10 END;
	IF ~I.Invoke(two,args,status) OR (status # 42) THEN RETURN 11 END;
	IF (Loader.Bind(target,one) # 0) OR ~I.Invoke(one,args,status) OR (status # 41) THEN RETURN 12 END;
	IF ~I.Close(one) OR ~I.Close(two) OR ~RangeCount(0) OR (C.Collect() < 0) THEN RETURN 13 END;
	(* A never-invoked handle can be closed without running its body. *)
	IF (Loader.Bind(target,one) # 0) OR ~RangeCount(1) OR ~I.Close(one) OR ~RangeCount(0) THEN RETURN 14 END;
	RETURN 0
END Run;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Run()) END Start;

END MappingProbe.

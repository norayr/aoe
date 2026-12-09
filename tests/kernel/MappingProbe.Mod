MODULE MappingProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Roots := KernelImageRoots, C := KernelCollector,
	Names := KernelCommandNames, Loader := KernelSymbolCheck, Paths := KernelObjectPaths, Sys := LinuxAMD64Syscalls;

VAR ranges: SIGNED32;

PROCEDURE Count(arg,first,limit: ADDRESS);
BEGIN INC(ranges) END Count;

PROCEDURE RangeCount(expected: SIGNED32): BOOLEAN;
BEGIN ranges := 0; Roots.Visit(Count,0); RETURN ranges = expected END RangeCount;

PROCEDURE Run(): SIGNED32;
VAR one,two: Loader.ModuleImage; target: Names.Target; args,empty: Args.List; word: ARRAY 1 OF ADDRESS;
	name: ARRAY 32 OF CHAR; number: ARRAY 8 OF CHAR; status: SIGNED32;
BEGIN
	Paths.Init; name := 'MappedCounter'; number := '42'; word[0] := ADDRESS OF number[0];
	Args.FromWords(word,1,args); Args.Slice(-1,empty);
	IF ~Names.Parse(ADDRESS OF name[0],target) OR (C.Enable() # 0) OR ~RangeCount(0) THEN RETURN 1 END;
	(* Binding is inert: the worker waits for the command, so draining it
	   during binding (or before that command) cannot finish. *)
	IF (Loader.BindModule(target,one) # 0) OR ~RangeCount(1) THEN RETURN 2 END;
	IF (Loader.BindModule(target,two) # 0) OR ~RangeCount(2) THEN RETURN 3 END;
	IF Loader.Invoke(one,'Add',args,status) OR Loader.Invoke(one,'Reset',args,status) OR
		Loader.Invoke(one,'Missing',args,status) THEN RETURN 4 END;
	IF ~Loader.Invoke(one,'Next',args,status) OR (status # 41) THEN RETURN 5 END;
	IF ~Loader.Invoke(two,'Next',args,status) OR (status # 41) THEN RETURN 5 END;
	IF (C.Collect() < 0) OR ~RangeCount(2) THEN RETURN 6 END;
	IF ~Loader.Invoke(one,'Next',empty,status) OR (status # 1) THEN RETURN 7 END;
	IF ~Loader.Invoke(one,'Increment',empty,status) OR (status # 0) THEN RETURN 8 END;
	IF ~Loader.Invoke(one,'Expect',args,status) OR (status # 0) THEN RETURN 8 END;
	IF ~Loader.Invoke(two,'Expect',args,status) OR (status # 1) THEN RETURN 8 END;
	IF Args.CurrentItem(0) # 0 THEN RETURN 9 END;
	IF ~Loader.Close(one) OR ~Loader.Close(one) OR Loader.Invoke(one,'Next',args,status) OR ~RangeCount(1) THEN RETURN 10 END;
	IF ~Loader.Invoke(two,'Next',args,status) OR (status # 42) THEN RETURN 11 END;
	IF (Loader.BindModule(target,one) # 0) OR ~Loader.Invoke(one,'Next',args,status) OR (status # 41) THEN RETURN 12 END;
	IF ~Loader.Close(one) OR ~Loader.Close(two) OR ~RangeCount(0) OR (C.Collect() < 0) THEN RETURN 13 END;
	(* A never-invoked handle can be closed without running its body. *)
	IF (Loader.BindModule(target,one) # 0) OR ~RangeCount(1) OR ~Loader.Close(one) OR ~RangeCount(0) THEN RETURN 14 END;
	RETURN 0
END Run;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Run()) END Start;

END MappingProbe.

MODULE MappedCounter;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Commands, MappedSeed;

TYPE Worker = OBJECT
	VAR ready,done: BOOLEAN;

	PROCEDURE Release;
	BEGIN {EXCLUSIVE}
		ready := TRUE;
		AWAIT(done)
	END Release;

BEGIN {ACTIVE}
	BEGIN {EXCLUSIVE} AWAIT(ready); done := TRUE END
END Worker;

VAR counter: SIGNED32; worker: Worker;

PROCEDURE Next*(CONST args: Args.List): SIGNED32;
BEGIN
	IF (args.count # 1) OR (Args.Item(args,0) # Args.CurrentItem(0)) THEN RETURN 1 END;
	IF counter = 40 THEN worker.Release END;
	INC(counter); RETURN counter
END Next;

PROCEDURE Add*(amount: SIGNED32);
BEGIN INC(counter,amount) END Add;

PROCEDURE Increment*;
BEGIN Add(1) END Increment;

PROCEDURE Expect*(context: Commands.Context);
VAR expected: SIGNED32;
BEGIN
	IF ~context.arg.GetInteger(expected,FALSE) OR (counter # expected) THEN context.result := Commands.NoMatch END
END Expect;

BEGIN
	IF Args.CurrentItem(0) = 0 THEN counter := MappedSeed.Get() END;
	NEW(worker)
END MappedCounter.

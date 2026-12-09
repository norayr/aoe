MODULE MappedSeed;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments;

VAR value: SIGNED32;

TYPE Step = OBJECT
	VAR done: BOOLEAN;
	PROCEDURE Wait;
	BEGIN {EXCLUSIVE} AWAIT(done) END Wait;
BEGIN {ACTIVE}
	BEGIN {EXCLUSIVE} INC(value); done := TRUE END
END Step;

PROCEDURE Get*(): SIGNED32;
BEGIN RETURN value END Get;

PROCEDURE Read*(CONST args: Args.List): SIGNED32;
BEGIN RETURN value END Read;

PROCEDURE Bump*;
VAR step: Step;
BEGIN NEW(step); step.Wait END Bump;

PROCEDURE Reset*;
BEGIN value := 0 END Reset;

BEGIN value := 40
END MappedSeed.

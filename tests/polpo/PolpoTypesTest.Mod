MODULE PolpoTypesTest;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Commands, PolpoTypes;

PROCEDURE Run*(context: Commands.Context);
VAR value: SIGNED32; large: PolpoTypes.Large; real: PolpoTypes.Double;
BEGIN
	ASSERT(SIZEOF(PolpoTypes.Small) = 1);
	ASSERT(SIZEOF(PolpoTypes.Word) = 4);
	ASSERT(SIZEOF(PolpoTypes.Large) = 8);
	ASSERT(SIZEOF(PolpoTypes.Double) = 8);
	(* Existing Active Oberon defaults must remain unchanged on amd64. *)
	ASSERT(SIZEOF(INTEGER) = 4);
	ASSERT(SIZEOF(LONGINTEGER) = 8);
	ASSERT(SIZEOF(REAL) = 8);
	value := 2147483646; PolpoTypes.Increment(value);
	ASSERT(value = 2147483647);
	large := 4294967296; ASSERT(large > value);
	real := 1.5; ASSERT(real = 1.5);
	context.out.String("polpo type aliases passed"); context.out.Ln;
END Run;

END PolpoTypesTest.

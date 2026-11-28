MODULE PolpoTypes;
(* SPDX-License-Identifier: GPL-3.0-only *)

(* Export the aliases across an A2 symbol file, not only within one module. *)
TYPE
	Small* = SHORTINT;
	Word* = LONGINT;
	Large* = HUGEINT;
	Double* = LONGREAL;

PROCEDURE Increment*(VAR value: Word);
BEGIN INC(value) END Increment;

END PolpoTypes.

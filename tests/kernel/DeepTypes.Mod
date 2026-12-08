MODULE DeepTypes;
(* SPDX-License-Identifier: GPL-3.0-only *)

TYPE Base* = OBJECT
	PROCEDURE Value*(): SIGNED32;
	BEGIN RETURN 1 END Value;
END Base;
	Second* = OBJECT (Base) END Second;
	Third* = OBJECT (Second) END Third;
	Fourth* = OBJECT (Third) END Fourth;
	Leaf* = OBJECT (Fourth)
		PROCEDURE Value*(): SIGNED32;
		BEGIN RETURN 42 END Value;
	END Leaf;
	Sibling* = OBJECT (Fourth) END Sibling;

PROCEDURE Make*(): Base;
VAR leaf: Leaf;
BEGIN NEW(leaf); RETURN leaf END Make;

END DeepTypes.

MODULE RegexCompatibility;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT regex, Commands;

PROCEDURE Run*(context: Commands.Context);
VAR p: regex.Pattern; error, pos, first, last: SIGNED32;
	pattern, text: ARRAY 64 OF CHAR;
BEGIN
	pattern := "^ab[0-9]$"; text := "AB1";
	regex.Compile(pattern, TRUE, p, error, pos);
	ASSERT(error = regex.noerror);
	regex.Search(p, text, first, last);
	ASSERT((first = 0) & (last = 3));
	text := "ABx"; regex.Search(p, text, first, last);
	ASSERT(last = -1);
	context.out.String("polpo regex compatibility passed"); context.out.Ln;
END Run;

END RegexCompatibility.

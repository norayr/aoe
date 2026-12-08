MODULE ContextCommand;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Commands, Streams;

TYPE Context = Commands.Context;

PROCEDURE Filter*(context: Context);
VAR word: ARRAY 128 OF CHAR; ch: CHAR;
BEGIN
	WHILE context.arg.GetString(word) DO
		context.out.Char('['); context.out.String(word); context.out.Char(']')
	END;
	context.out.Char(0AX);
	LOOP
		context.in.Char(ch);
		IF context.in.res # Streams.Ok THEN EXIT END;
		context.out.Char(ch)
	END;
	IF context.in.res # Streams.EOF THEN context.result := Commands.CommandError END
END Filter;

PROCEDURE Error*(context: Commands.Context);
BEGIN context.error.String('context error'); context.error.Ln; context.result := Commands.CommandError END Error;

PROCEDURE NoMatch*(context: Commands.Context);
BEGIN context.result := Commands.NoMatch END NoMatch;

(* A CONST parameter has a different Fox signature and is not a command. *)
PROCEDURE Wrong*(CONST context: Commands.Context);
BEGIN context.out.String('wrong signature'); context.out.Ln END Wrong;

END ContextCommand.

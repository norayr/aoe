MODULE KernelSystemClock;
(* SPDX-License-Identifier: GPL-3.0-only *)
(* Shell subset of A2 System.Time and System.Wait (System.Mod, TF). *)

IMPORT Args := KernelArguments, Clock, Commands, Dates, IO := KernelIO, KernelContextCall, Strings;

PROCEDURE Time*(): SIGNED64;
VAR text: ARRAY 32 OF CHAR; n: SIGNED64;
BEGIN
	Dates.FormatDateTime('dd.mm.yyyy hh:nn:ss',Dates.Now(),text);
	n := Strings.Length(text); text[n] := 0DX; text[n+1] := 0AX;
	IF IO.WriteAll(1,text,n+2) # 0 THEN RETURN 1 ELSE RETURN 0 END
END Time;

PROCEDURE Wait*(CONST args: Args.List): SIGNED64;
VAR context: Commands.Context; milliseconds: SIGNED32;
BEGIN
	IF args.count = 0 THEN RETURN 0 END;
	context := KernelContextCall.Open(args);
	IF context = NIL THEN RETURN 1 END;
	IF context.arg.GetInteger(milliseconds,FALSE) & (milliseconds > 0) THEN
		IF Clock.SleepMillis(milliseconds) # 0 THEN IO.ErrorLine('System.Wait: cannot sleep'); RETURN 1 END
	END;
	RETURN 0
END Wait;

END KernelSystemClock.

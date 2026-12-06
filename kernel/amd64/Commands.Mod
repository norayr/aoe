MODULE Commands;
(* SPDX-License-Identifier: GPL-3.0-only *)
(* The Context contract from A2 Commands.Mod (Pieter Muller, ETH Zurich,
   2001), without the hosted loader and command-activation services. *)

IMPORT KernelIO, KernelLog, Streams;

CONST Ok* = 0; NoMatch* = 1;
	CommandNotFound* = 3901; CommandError* = 3902; CommandParseError* = 3903; CommandTrapped* = 3904;

PROCEDURE Stdout(CONST buf: ARRAY OF CHAR; ofs,len: SIZE; propagate: BOOLEAN; VAR res: INTEGER);
BEGIN res := INTEGER(KernelIO.WriteRange(1,buf,ofs,len)) END Stdout;

PROCEDURE EmptyReader(): Streams.Reader;
VAR reader: Streams.StringReader;
BEGIN Streams.OpenStringReader(reader,''); RETURN reader END EmptyReader;

TYPE Context* = OBJECT
	VAR in-,arg-: Streams.Reader; out-,error-: Streams.Writer; caller-: OBJECT; result*: INTEGER;

	PROCEDURE & Init*(in,arg: Streams.Reader; out,error: Streams.Writer; caller: OBJECT);
	BEGIN
		IF in = NIL THEN in := EmptyReader() END;
		IF arg = NIL THEN arg := EmptyReader() END;
		IF out = NIL THEN NEW(out,Stdout,128) END;
		IF error = NIL THEN NEW(error,KernelLog.Send,128) END;
		SELF.in := in; SELF.arg := arg; SELF.out := out; SELF.error := error;
		SELF.caller := caller; SELF.result := Ok
	END Init;
END Context;

END Commands.

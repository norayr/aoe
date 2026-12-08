MODULE KernelContextCall;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, Commands, IO := KernelIO, Streams, Sys := LinuxAMD64Syscalls;

TYPE Command = PROCEDURE(context: Commands.Context);

(* Streams.GetString accepts optional quote delimiters but no escapes. Keep
   bare operands bare, and quote empty operands and those containing spaces. *)
PROCEDURE Encode(CONST args: Args.List; VAR tail: ARRAY OF CHAR; VAR size: SIGNED64): BOOLEAN;
VAR p,i,n,at,j: SIGNED64; ch,quote: CHAR; needsQuote,single,double: BOOLEAN;
BEGIN
	at := 0;
	FOR i := 0 TO args.count-1 DO
		p := Args.Item(args,i); n := 0; single := FALSE; double := FALSE;
		SYSTEM.GET(p,ch); needsQuote := (ch = 0X) OR (ch = 22X) OR (ch = 27X);
		WHILE ch # 0X DO
			IF (n >= LEN(tail)-at-3) OR (ch = 0AX) OR (ch = 0DX) THEN RETURN FALSE END;
			needsQuote := needsQuote OR (ch <= ' ');
			single := single OR (ch = 27X); double := double OR (ch = 22X);
			INC(n); SYSTEM.GET(p+n,ch)
		END;
		IF at+n+3 > LEN(tail) THEN RETURN FALSE END;
		IF needsQuote THEN
			IF single & double THEN RETURN FALSE END;
			IF double THEN quote := 27X ELSE quote := 22X END;
			tail[at] := quote; INC(at)
		END;
		FOR j := 0 TO n-1 DO SYSTEM.GET(p+j,tail[at]); INC(at) END;
		IF needsQuote THEN tail[at] := quote; INC(at) END;
		tail[at] := ' '; INC(at)
	END;
	size := at; RETURN TRUE
END Encode;

(* Borrow stdin as a forward-only stream. Fill to min, not size: a pipe
   reader must not wait for a full buffer if bytes are already available. *)
PROCEDURE Receive(VAR buf: ARRAY OF CHAR; ofs,size,min: SIZE; VAR len: SIZE; VAR res: INTEGER);
VAR n: SIGNED64;
BEGIN
	len := 0; res := Streams.Ok;
	IF size = 0 THEN RETURN END;
	REPEAT
		REPEAT n := Sys.Call3(0,0,ADDRESS OF buf[ofs+len],size-len) UNTIL n # -4;
		IF n < 0 THEN res := INTEGER(n); RETURN END;
		IF n = 0 THEN IF len < min THEN res := Streams.EOF END; RETURN END;
		INC(len,n)
	UNTIL len >= min
END Receive;

PROCEDURE Open*(CONST args: Args.List): Commands.Context;
VAR text: ARRAY 16384 OF CHAR; size: SIGNED64; input: Streams.Reader; words: Streams.StringReader; context: Commands.Context;
BEGIN
	IF ~Encode(args,text,size) THEN IO.ErrorLine('kernelcli: arguments cannot be represented in Commands.Context'); RETURN NIL END;
	NEW(words,MAX(size,1)); words.SetRaw(text,0,size);
	Streams.OpenReader(input,Receive);
	NEW(context,input,words,NIL,NIL,NIL);
	RETURN context
END Open;

PROCEDURE Invoke*(at: ADDRESS; context: Commands.Context);
VAR command: Command;
BEGIN command := SYSTEM.VAL(Command,at); command(context) END Invoke;

PROCEDURE Finish*(context: Commands.Context): SIGNED32;
BEGIN
	context.out.Update; context.error.Update;
	IF (context.out.res # Streams.Ok) OR (context.error.res # Streams.Ok) THEN RETURN 1 END;
	IF context.result = Commands.Ok THEN RETURN 0 END;
	IF context.result # Commands.NoMatch THEN IO.ErrorLine('Command not successful') END;
	RETURN 1
END Finish;

END KernelContextCall.

MODULE KernelCompileCommand;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, Commands, Compiler, FoxAMDBackend,
	FoxBackend, FoxFormats, FoxFrontend, FoxGenericObjectFile, FoxOberonFrontend,
	FoxTextualSymbolFile, Files, IO := KernelIO, Streams;

(* Bridge literal Linux argv words to the seekable command tail that Fox's
   staged option parser expects. Quote each source name and each option value
   so spaces and command punctuation in a word are not parsed as syntax. *)
PROCEDURE Encode(CONST args: Args.List; VAR tail: ARRAY OF CHAR): BOOLEAN;
VAR arg,at,start,len,eq,i: SIGNED64; ch,quote: CHAR; options,single,double: BOOLEAN;
BEGIN
	at := 0; options := TRUE;
	FOR arg := 0 TO args.count-1 DO
		start := Args.Item(args,arg);
		IF options & Args.Matches(start,'--') THEN options := FALSE
		ELSE
			len := 0; eq := -1; single := FALSE; double := FALSE;
			LOOP
				SYSTEM.GET(start+len,ch);
				IF ch = 0X THEN EXIT END;
				IF len >= LEN(tail)-at-5 THEN RETURN FALSE END;
				IF (ch = '=') & (eq < 0) THEN eq := len END;
				INC(len)
			END;
			IF (len = 0) OR (len >= LEN(tail)-at-4) THEN RETURN FALSE END;
			SYSTEM.GET(start,ch);
			options := options & (ch = '-'); i := 0;
			(* GetStringParameter must still have room to consume the closing quote. *)
			IF ~options & (len >= Files.PrefixLength+Files.NameLength-1) THEN RETURN FALSE END;
			IF options THEN
				WHILE (i < len) & ((eq < 0) OR (i <= eq)) DO
					SYSTEM.GET(start+i,ch);
					IF (ch <= ' ') OR (ch = 22X) OR (ch = 27X) THEN RETURN FALSE END;
					tail[at] := ch; INC(at); INC(i)
				END
			END;
			IF ~options OR (eq >= 0) THEN
				WHILE i < len DO
					SYSTEM.GET(start+i,ch);
					single := single OR (ch = 27X); double := double OR (ch = 22X); INC(i)
				END;
				IF single & double THEN RETURN FALSE END;
				IF double THEN quote := 27X ELSE quote := 22X END;
				tail[at] := quote; INC(at);
				IF options THEN i := eq+1 ELSE i := 0 END;
				WHILE i < len DO SYSTEM.GET(start+i,tail[at]); INC(at); INC(i) END;
				tail[at] := quote; INC(at)
			END;
			tail[at] := ' '; INC(at)
		END
	END;
	tail[at] := 0X; RETURN TRUE
END Encode;

PROCEDURE Run*(CONST args: Args.List): SIGNED32;
VAR tail: ARRAY 16384 OF CHAR; arg: Streams.StringReader; context: Commands.Context;
BEGIN
	IF args.count = 0 THEN IO.ErrorLine('usage: Compiler.Compile [Fox options] source.Mod ...'); RETURN 2 END;
	IF ~Encode(args,tail) THEN IO.ErrorLine('Compiler.Compile: arguments too long or cannot be quoted'); RETURN 2 END;
	Streams.OpenStringReader(arg,tail);
	NEW(context,NIL,arg,NIL,NIL,NIL);
	Compiler.Compile(context); context.out.Update; context.error.Update;
	IF context.result = Commands.Ok THEN RETURN 0 ELSE RETURN 1 END
END Run;

BEGIN
	FoxBackend.InstallAMD(FoxAMDBackend.Get);
	FoxFrontend.InstallOberon(FoxOberonFrontend.Get);
	FoxFormats.InstallFormats(FoxTextualSymbolFile.Get,FoxGenericObjectFile.Get)
END KernelCompileCommand.

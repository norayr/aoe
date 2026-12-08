MODULE Debugging;
(* SPDX-License-Identifier: GPL-3.0-only *)
(* Stream diagnostics following A2 Debugging.Mod. Raw backtraces do not
   require the hosted procedure descriptors or reflection runtime. *)

IMPORT SYSTEM, Args := KernelArguments, KernelLog, T := KernelThreads, Streams, StringPool;

VAR Log-: Streams.Writer;

PROCEDURE String*(CONST text: ARRAY OF CHAR);
BEGIN Log.String(text) END String;

PROCEDURE Str*(CONST text: ARRAY OF CHAR);
BEGIN String(text) END Str;

PROCEDURE Int*(value: SIGNED64; width: INTEGER);
BEGIN Log.Int(value,width) END Int;

PROCEDURE Address*(value: ADDRESS);
BEGIN Log.Address(value) END Address;

PROCEDURE Hex*(value: SIGNED64; width: SIGNED32);
BEGIN Log.Hex(value,width) END Hex;

PROCEDURE Set*(value: SET);
VAR i: SIGNED32; first: BOOLEAN;
BEGIN
	Log.Char('{'); first := TRUE;
	FOR i := MIN(SET) TO MAX(SET) DO
		IF i IN value THEN
			IF first THEN first := FALSE ELSE Log.Char(',') END;
			Log.Int(i,1)
		END
	END;
	Log.Char('}')
END Set;

PROCEDURE Type*(value: ANY);
BEGIN
	IF value = NIL THEN Log.String('NIL (no type)')
	ELSE Log.String('unknown (no reflection)')
	END
END Type;

PROCEDURE Str0*(index: StringPool.Index);
VAR name: ARRAY 256 OF CHAR;
BEGIN StringPool.GetString(index,name); Log.String(name) END Str0;

PROCEDURE Update*;
BEGIN Log.Update END Update;

PROCEDURE Ln*;
BEGIN Log.Ln; Update END Ln;

PROCEDURE TraceBack*;
VAR frame,caller,pc,bottom,top: ADDRESS; depth: SIGNED32;
BEGIN
	frame := SYSTEM.GetFramePointer();
	IF ~T.CurrentStack(bottom,top) THEN bottom := SYSTEM.GetStackPointer(); top := Args.EntryStackTop() END;
	Log.Ln; Log.String('stack return addresses:'); Log.Ln;
	depth := 0;
	WHILE (top > bottom+2*SIZEOF(ADDRESS)) & (frame >= bottom) & (frame <= top-2*SIZEOF(ADDRESS)) &
		(frame MOD SIZEOF(ADDRESS) = 0) & (depth < 32) DO
		SYSTEM.GET(frame,caller); SYSTEM.GET(frame+SIZEOF(ADDRESS),pc);
		Log.Address(pc); Log.Ln; INC(depth);
		IF caller > frame THEN frame := caller ELSE frame := 0 END
	END;
	Update
END TraceBack;

BEGIN Streams.OpenWriter(Log,KernelLog.Send) END Debugging.

MODULE KernelCommandNames;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM;

CONST Directory* = "obj/amd64/";
	NoEntry* = 0; Typed* = 1; Plain* = 2; Status* = 3; Context* = 4;
TYPE Identifier* = ARRAY 128 OF CHAR;
	Target* = RECORD
		module*, proc*: Identifier; path*: ARRAY 144 OF CHAR;
		fingerprint, plainFingerprint: SIGNED64; signature: SIGNED32; named: BOOLEAN
	END;

(* The v8 alias fingerprint includes the fully qualified name. Compute the
   supported signatures using FoxFingerprinter.VisitProcedure,
   FPVisibility and FPSignature, without needing a compiler or a .Sym. *)
PROCEDURE Mix(fp, value: SIGNED64): SIGNED64;
BEGIN RETURN SYSTEM.VAL(SIGNED64,SYSTEM.VAL(SET64,ROT(fp,7)) / SYSTEM.VAL(SET64,value)) END Mix;

PROCEDURE Text(fp: SIGNED64; CONST text: ARRAY OF CHAR): SIGNED64;
VAR i: SIGNED32;
BEGIN i := 0; WHILE text[i] # 0X DO fp := Mix(fp,ORD(text[i])); INC(i) END; RETURN fp END Text;

(* VisitPointerType over Commands.Context and its anonymous base record.
   VisitRecordType includes the existing constructor's qualified name. *)
PROCEDURE ContextType(): SIGNED64;
CONST Composite = 15; RecordType = 6; Method = 13; PointerType = 13; BasicType = 1;
VAR record,pointer: SIGNED64;
BEGIN
	record := Mix(Composite,RecordType);
	record := Mix(Mix(Text(record,"Commands"),0),0);
	record := Mix(Text(Mix(record,Method),"Commands.Context.Init"),0);
	pointer := Mix(PointerType,BasicType);
	pointer := Mix(Text(pointer,"Commands"),0); pointer := Mix(Text(pointer,"Context"),0);
	RETURN Mix(pointer,record)
END ContextType;

PROCEDURE Fingerprint(CONST module, proc: Identifier; signature: SIGNED32): SIGNED64;
CONST ExportedProcedure = 7; Public = 1; Signed32Type = 6; NoResult = 12; ConstParameter = 3;
	Composite = 15; RecordType = 6; ValueParameter = 1;
VAR fp, list: SIGNED64;
BEGIN
	fp := Mix(Text(ExportedProcedure,module),ORD('.')); fp := Mix(Text(fp,proc),0); fp := Mix(fp,Public);
	IF signature = Plain THEN RETURN Mix(fp,NoResult) END;
	IF signature = Context THEN RETURN Mix(Mix(Mix(fp,NoResult),ValueParameter),ContextType()) END;
	fp := Mix(fp,Signed32Type);
	IF signature = Status THEN RETURN fp END;
	list := Mix(Composite,RecordType);
	list := Mix(Text(list,"KernelArguments"),0); list := Mix(Text(list,"List"),0);
	RETURN Mix(Mix(fp,ConstParameter),list)
END Fingerprint;

PROCEDURE Match*(CONST target: Target; fingerprint: SIGNED64; contextCommands: BOOLEAN): SIGNED32;
BEGIN
	IF target.signature = NoEntry THEN RETURN NoEntry END;
	IF fingerprint = target.fingerprint THEN RETURN target.signature END;
	IF target.named & (fingerprint = target.plainFingerprint) THEN RETURN Plain END;
	IF target.named & contextCommands & (fingerprint = Fingerprint(target.module,target.proc,Context)) THEN RETURN Context END;
	RETURN NoEntry
END Match;

PROCEDURE Append(VAR dest: ARRAY OF CHAR; VAR n: SIGNED32; CONST text: ARRAY OF CHAR);
VAR i: SIGNED32;
BEGIN i := 0; WHILE text[i] # 0X DO dest[n] := text[i]; INC(n); INC(i) END; dest[n] := 0X END Append;

(* A bare module selects a listing; a second identifier selects a command. *)
PROCEDURE Parse*(name: ADDRESS; VAR target: Target): BOOLEAN;
VAR p: ADDRESS; ch: CHAR; n: SIGNED32;
	PROCEDURE Part(VAR id: Identifier): BOOLEAN;
	VAR n: SIGNED32;
	BEGIN
		n := 0; SYSTEM.GET(p,ch);
		WHILE ((ch >= 'A') & (ch <= 'Z')) OR ((ch >= 'a') & (ch <= 'z')) OR (ch = '_') OR
			((n > 0) & (ch >= '0') & (ch <= '9')) DO
			IF n = LEN(id)-1 THEN RETURN FALSE END;
			id[n] := ch; INC(n); INC(p); SYSTEM.GET(p,ch)
		END;
		id[n] := 0X; RETURN n > 0
	END Part;
BEGIN
	p := name; target.named := TRUE; IF ~Part(target.module) THEN RETURN FALSE END;
	IF ch = '.' THEN
		INC(p); IF ~Part(target.proc) THEN RETURN FALSE END;
		target.signature := Typed; target.fingerprint := Fingerprint(target.module,target.proc,Typed);
		target.plainFingerprint := Fingerprint(target.module,target.proc,Plain)
	ELSE target.proc[0] := 0X; target.signature := NoEntry END;
	IF ch # 0X THEN RETURN FALSE END;
	n := 0; Append(target.path,n,Directory); Append(target.path,n,target.module); Append(target.path,n,".Obj");
	RETURN TRUE
END Parse;

PROCEDURE Plugin*(command: BOOLEAN; VAR target: Target);
VAR n: SIGNED32;
BEGIN
	n := 0; Append(target.module,n,"KernelPlugin"); n := 0; target.named := FALSE;
	IF command THEN Append(target.proc,n,"Command"); target.signature := Typed
	ELSE Append(target.proc,n,"Run"); target.signature := Status END;
	target.fingerprint := Fingerprint(target.module,target.proc,target.signature)
END Plugin;

END KernelCommandNames.

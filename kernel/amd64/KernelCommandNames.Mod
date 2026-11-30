MODULE KernelCommandNames;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM;

CONST Directory* = "obj/amd64/";
TYPE Identifier* = ARRAY 128 OF CHAR;
	Target* = RECORD module*, proc*: Identifier; path*: ARRAY 144 OF CHAR; fingerprint*: SIGNED64 END;

(* The v8 alias fingerprint includes the fully qualified name. Compute the
   one supported named signature using FoxFingerprinter.VisitProcedure,
   FPVisibility and FPSignature, without needing a compiler or a .Sym. *)
PROCEDURE Mix(fp, value: SIGNED64): SIGNED64;
BEGIN RETURN SYSTEM.VAL(SIGNED64,SYSTEM.VAL(SET64,ROT(fp,7)) / SYSTEM.VAL(SET64,value)) END Mix;

PROCEDURE Text(fp: SIGNED64; CONST text: ARRAY OF CHAR): SIGNED64;
VAR i: SIGNED32;
BEGIN i := 0; WHILE text[i] # 0X DO fp := Mix(fp,ORD(text[i])); INC(i) END; RETURN fp END Text;

PROCEDURE TypedFP(CONST module, proc: Identifier): SIGNED64;
CONST ExportedProcedure = 7; Public = 1; Signed32Type = 6; ConstParameter = 3;
	Composite = 15; RecordType = 6;
VAR fp, list: SIGNED64;
BEGIN
	list := Mix(Composite,RecordType);
	list := Mix(Text(list,"KernelArguments"),0); list := Mix(Text(list,"List"),0);
	fp := Mix(Text(ExportedProcedure,module),ORD('.')); fp := Mix(Text(fp,proc),0);
	RETURN Mix(Mix(Mix(Mix(fp,Public),Signed32Type),ConstParameter),list)
END TypedFP;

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
	p := name; IF ~Part(target.module) THEN RETURN FALSE END;
	IF ch = '.' THEN
		INC(p); IF ~Part(target.proc) THEN RETURN FALSE END;
		target.fingerprint := TypedFP(target.module,target.proc)
	ELSE target.proc[0] := 0X; target.fingerprint := 0 END;
	IF ch # 0X THEN RETURN FALSE END;
	n := 0; Append(target.path,n,Directory); Append(target.path,n,target.module); Append(target.path,n,".Obj");
	RETURN TRUE
END Parse;

PROCEDURE Plugin*(command: BOOLEAN; VAR target: Target);
VAR n: SIGNED32;
BEGIN
	n := 0; Append(target.module,n,"KernelPlugin"); n := 0;
	IF command THEN Append(target.proc,n,"Command"); target.fingerprint := TypedFP(target.module,target.proc)
	ELSE Append(target.proc,n,"Run"); target.fingerprint := 01B2E670038CD9D07H END
END Plugin;

END KernelCommandNames.

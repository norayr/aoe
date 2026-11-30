MODULE KernelObjects;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT H := KernelObjectHeaders, S := KernelObjectSections, Names := KernelCommandNames, KernelCommandList,
	KernelSymbolCheck, KernelIO, Args := KernelArguments;

PROCEDURE Check*(CONST args: Args.List): SIGNED64;
BEGIN RETURN KernelSymbolCheck.Check(args) END Check;

PROCEDURE Relocate*(CONST args: Args.List): SIGNED64;
BEGIN RETURN KernelSymbolCheck.Relocate(args) END Relocate;

PROCEDURE Run*(CONST args: Args.List): SIGNED64;
BEGIN RETURN KernelSymbolCheck.Run(args) END Run;

PROCEDURE Dispatch*(name: ADDRESS; CONST operands: Args.List): SIGNED64;
VAR target: Names.Target;
BEGIN
	IF ~Names.Parse(name,target) THEN KernelIO.ErrorLine("kernelcli: unknown command (expected Module.Procedure or Module)"); RETURN 2 END;
	IF target.proc[0] = 0X THEN
		IF operands.count # 0 THEN KernelIO.ErrorLine("kernelcli: a module listing takes no operands"); RETURN 2 END;
		RETURN KernelCommandList.List(target)
	END;
	RETURN KernelSymbolCheck.Dispatch(target,operands)
END Dispatch;

PROCEDURE Symbol(kind: SIGNED32; CONST h: H.Header; CONST name: H.Name; fp: SIGNED64): SIGNED32;
VAR text: ARRAY 1024 OF CHAR; hex: ARRAY 19 OF CHAR; i, digit: SIGNED32; res: SIGNED64;
BEGIN
	IF ~H.Format(h,name,text) THEN RETURN -1 END;
	hex[0] := '0'; hex[1] := 'x'; hex[18] := 0X;
	FOR i := 17 TO 2 BY -1 DO
		digit := SIGNED32(fp MOD 16); fp := LSH(fp,-4);
		IF digit < 10 THEN hex[i] := CHR(ORD('0')+digit) ELSE hex[i] := CHR(ORD('a')+digit-10) END
	END;
	CASE kind OF
	| S.Section: res := KernelIO.WriteAll(1,"section ",8)
	| S.Alias, S.CodeAlias: res := KernelIO.WriteAll(1,"alias ",6)
	| S.Reference: res := KernelIO.WriteAll(1,"references ",11)
	ELSE RETURN -1 END;
	IF (res # 0) OR (KernelIO.WriteAll(1,hex,18) # 0) OR (KernelIO.WriteAll(1," ",1) # 0) OR (KernelIO.WriteLine(1,text) # 0) THEN RETURN -1 END;
	RETURN 0
END Symbol;

PROCEDURE Show(CONST header: H.Header; CONST names: H.Names; CONST label: ARRAY OF CHAR): BOOLEAN;
VAR i: SIGNED32; text: ARRAY 1024 OF CHAR;
BEGIN
	FOR i := 0 TO names.count-1 DO
		IF ~H.Format(header,names.entry[i],text) OR (KernelIO.WriteAll(1,label,LEN(label)-1) # 0) OR
			(KernelIO.WriteLine(1,text) # 0) THEN RETURN FALSE END
	END;
	RETURN TRUE
END Show;

PROCEDURE Inspect*(CONST args: Args.List): SIGNED64;
VAR r: H.Reader; h: H.Header; sections: BOOLEAN;
BEGIN
	sections := (args.count = 1) & Args.Matches(Args.Item(args,0),"--sections");
	IF (args.count # 0) & ~sections THEN KernelIO.ErrorLine("usage: kernelcli KernelObjects.Inspect [--sections] < module.Obj"); RETURN 2 END;
	H.Open(r,0);
	IF ~H.Read(r,h) THEN KernelIO.ErrorLine("cannot read binary FoxOFB v8 header (invalid, truncated or over limit)"); RETURN 1 END;
	IF ~Show(h,h.offers,"offers ") OR ~Show(h,h.requires,"requires ") THEN RETURN 1 END;
	IF sections & ~S.Read(r,h,Symbol,NIL) THEN KernelIO.ErrorLine("cannot inspect FoxOFB v8 sections"); RETURN 1 END;
	RETURN 0
END Inspect;

END KernelObjects.

MODULE KernelObjects;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT H := KernelObjectHeaders, KernelIO, Args := KernelArguments;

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
VAR r: H.Reader; h: H.Header;
BEGIN
	IF args.count # 0 THEN KernelIO.ErrorLine("usage: kernelcli KernelObjects.Inspect < module.Obj"); RETURN 2 END;
	H.Open(r,0);
	IF ~H.Read(r,h) THEN KernelIO.ErrorLine("cannot read binary FoxOFB v8 header (invalid, truncated or over limit)"); RETURN 1 END;
	IF ~Show(h,h.offers,"offers ") OR ~Show(h,h.requires,"requires ") THEN RETURN 1 END;
	RETURN 0
END Inspect;

END KernelObjects.

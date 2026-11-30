MODULE KernelCommandList;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT H := KernelObjectHeaders, S := KernelObjectSections, Names := KernelCommandNames,
	KernelIO, Sys := LinuxAMD64Syscalls;

(* Keep pool indices until the last section and the ABI marker have been
   checked. A truncated object must not produce a plausible partial list. *)
TYPE Catalog = OBJECT
	VAR procedures: ARRAY 2048 OF SIGNED32; count: SIGNED32; tagged: BOOLEAN;
	PROCEDURE Visit(kind: SIGNED32; CONST h: H.Header; CONST name: H.Name; fp: SIGNED64): SIGNED32;
	VAR text: ARRAY 256 OF CHAR; candidate: Names.Target;
	BEGIN
		IF ~S.CheckMarker(kind,h,name,tagged) THEN KernelIO.ErrorLine("incompatible kernel ABI marker"); RETURN -1 END;
		IF (kind = S.CodeAlias) & (name[0] = h.offers.entry[0][0]) & (name[1] >= 0) & (name[2] = -1) &
			H.Format(h,name,text) & Names.Parse(ADDRESS OF text[0],candidate) & (fp = candidate.fingerprint) THEN
			IF count = LEN(procedures) THEN KernelIO.ErrorLine("command list limit exceeded"); RETURN -1 END;
			procedures[count] := name[1]; INC(count)
		END;
		RETURN 0
	END Visit;
	PROCEDURE Print(CONST h: H.Header): BOOLEAN;
	VAR i: SIGNED32; text: ARRAY 256 OF CHAR; name: H.Name;
	BEGIN
		name[0] := h.offers.entry[0][0]; name[2] := -1;
		FOR i := 0 TO count-1 DO
			name[1] := procedures[i];
			IF ~H.Format(h,name,text) OR (KernelIO.WriteLine(1,text) # 0) THEN RETURN FALSE END
		END;
		RETURN TRUE
	END Print;
END Catalog;

PROCEDURE List*(CONST target: Names.Target): SIGNED64;
VAR r: H.Reader; h: H.Header; fd, closed: SIGNED64; catalog: Catalog; ok: BOOLEAN;
BEGIN
	NEW(catalog); IF catalog = NIL THEN RETURN 1 END;
	REPEAT fd := Sys.Call6(257,-100,ADDRESS OF target.path[0],0,0,0,0) UNTIL fd # -4;
	IF fd < 0 THEN
		KernelIO.ErrorLine("kernelcli: cannot open module for listing:"); KernelIO.ErrorLine(target.path);
		IF fd = -2 THEN RETURN 2 ELSE RETURN 1 END
	END;
	H.Open(r,SIGNED32(fd)); ok := H.Read(r,h) & H.Offers(h,target.module) & S.Read(r,h,catalog.Visit,NIL);
	closed := Sys.Call3(3,fd,0,0);
	IF ~ok OR (closed # 0) THEN KernelIO.ErrorLine("cannot read command list for requested module"); RETURN 1 END;
	IF ~catalog.tagged THEN KernelIO.ErrorLine("missing kernel ABI marker"); RETURN 1 END;
	IF ~catalog.Print(h) THEN RETURN 1 END;
	RETURN 0
END List;

END KernelCommandList.

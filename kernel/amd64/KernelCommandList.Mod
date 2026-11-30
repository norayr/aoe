MODULE KernelCommandList;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT H := KernelObjectHeaders, S := KernelObjectSections, Names := KernelCommandNames, Paths := KernelObjectPaths,
	Dir := LinuxAMD64Directories, KernelIO, Sys := LinuxAMD64Syscalls;

(* Keep pool indices until the last section and the ABI marker have been
   checked. A truncated object must not produce a plausible partial list. *)
TYPE Offer* = PROCEDURE {DELEGATE}(CONST text: ARRAY OF CHAR): BOOLEAN;
	Catalog* = OBJECT
	VAR procedures: ARRAY 2048 OF SIGNED32; count: SIGNED32; tagged, probing: BOOLEAN;
	PROCEDURE Visit(kind: SIGNED32; CONST h: H.Header; CONST name: H.Name; fp: SIGNED64): SIGNED32;
	VAR text: ARRAY 256 OF CHAR; candidate: Names.Target;
	BEGIN
		IF ~S.CheckMarker(kind,h,name,tagged) THEN
			IF ~probing THEN KernelIO.ErrorLine("incompatible kernel ABI marker") END; RETURN -1
		END;
		IF (kind = S.CodeAlias) & (name[0] = h.offers.entry[0][0]) & (name[1] >= 0) & (name[2] = -1) &
			H.Format(h,name,text) & Names.Parse(ADDRESS OF text[0],candidate) & (fp = candidate.fingerprint) THEN
			IF probing THEN count := 1 (* only need to know whether a command exists *)
			ELSE
				IF count = LEN(procedures) THEN KernelIO.ErrorLine("command list limit exceeded"); RETURN -1 END;
				procedures[count] := name[1]; INC(count)
			END
		END;
		RETURN 0
	END Visit;
	PROCEDURE Read(fd: SIGNED32; CONST target: Names.Target; VAR h: H.Header; probe: BOOLEAN): BOOLEAN;
	VAR r: H.Reader;
	BEGIN
		count := 0; tagged := FALSE; probing := probe; H.Open(r,fd);
		RETURN H.Read(r,h) & H.Offers(h,target.module) & S.Read(r,h,Visit,NIL)
	END Read;
	PROCEDURE Emit(CONST h: H.Header; offer: Offer): BOOLEAN;
	VAR i: SIGNED32; text: ARRAY 256 OF CHAR; name: H.Name;
	BEGIN
		name[0] := h.offers.entry[0][0]; name[2] := -1;
		FOR i := 0 TO count-1 DO
			name[1] := procedures[i];
			IF ~H.Format(h,name,text) OR ~offer(text) THEN RETURN FALSE END
		END;
		RETURN TRUE
	END Emit;
END Catalog;

PROCEDURE Commands*(catalog: Catalog; CONST target: Names.Target; offer: Offer; quiet: BOOLEAN): SIGNED64;
VAR h: H.Header; fd, closed, flags: SIGNED64; ok: BOOLEAN;
BEGIN
	flags := 0; IF quiet THEN flags := 20800H END; (* O_NOFOLLOW | O_NONBLOCK for completion *)
	fd := Paths.Find(ADDRESS OF target.path[0],flags);
	IF fd < 0 THEN
		IF ~quiet THEN KernelIO.ErrorLine("kernelcli: cannot open module for listing:"); KernelIO.ErrorLine(target.path) END;
		IF fd = -2 THEN RETURN 2 ELSE RETURN 1 END
	END;
	ok := catalog.Read(SIGNED32(fd),target,h,FALSE);
	closed := Sys.Call3(3,fd,0,0);
	IF ~ok OR (closed # 0) THEN IF ~quiet THEN KernelIO.ErrorLine("cannot read command list for requested module") END; RETURN 1 END;
	IF ~catalog.tagged THEN IF ~quiet THEN KernelIO.ErrorLine("missing kernel ABI marker") END; RETURN 1 END;
	IF ~catalog.Emit(h,offer) THEN RETURN 1 END;
	RETURN 0
END Commands;

PROCEDURE Print(CONST text: ARRAY OF CHAR): BOOLEAN;
BEGIN RETURN KernelIO.WriteLine(1,text) = 0 END Print;

PROCEDURE List*(CONST target: Names.Target): SIGNED64;
VAR catalog: Catalog;
BEGIN NEW(catalog); IF catalog = NIL THEN RETURN 1 END; RETURN Commands(catalog,target,Print,FALSE) END List;

PROCEDURE ObjectName(VAR file: Dir.Filename; VAR target: Names.Target): BOOLEAN;
VAR n: SIGNED32; ok: BOOLEAN;
BEGIN
	n := 0; WHILE file[n] # 0X DO INC(n) END;
	IF (n < 5) OR (file[n-4] # '.') OR (file[n-3] # 'O') OR (file[n-2] # 'b') OR (file[n-1] # 'j') THEN RETURN FALSE END;
	file[n-4] := 0X; ok := Names.Parse(ADDRESS OF file[0],target) & (target.proc[0] = 0X); file[n-4] := '.'; RETURN ok
END ObjectName;

PROCEDURE Compare(CONST a,b: Names.Identifier): SIGNED32;
VAR i: SIGNED32;
BEGIN i := 0; WHILE (a[i] # 0X) & (a[i] = b[i]) DO INC(i) END; RETURN ORD(a[i])-ORD(b[i]) END Compare;

PROCEDURE ModuleNames*(catalog: Catalog; offer: Offer; quiet: BOOLEAN): SIGNED64;
VAR c: Dir.Cursor; file: Dir.Filename; target: Names.Target; h: H.Header;
	modules: ARRAY 256 OF Names.Identifier; count, i: SIGNED32; opened: BOOLEAN;

	PROCEDURE Scan(CONST path: ARRAY OF CHAR; installed: BOOLEAN): BOOLEAN;
	VAR i,j,next: SIGNED32; fd: SIGNED64; found: BOOLEAN;
	BEGIN
		IF ~Dir.Open(c,path) THEN RETURN TRUE END;
		opened := TRUE;
		LOOP
			next := Dir.Next(c,file); IF next <= 0 THEN EXIT END;
			IF ObjectName(file,target) & (~installed OR ~Paths.Shadow(ADDRESS OF target.path[0])) THEN
				fd := Dir.OpenRegular(c,file);
				IF fd >= 0 THEN
					found := catalog.Read(SIGNED32(fd),target,h,TRUE) & catalog.tagged & (catalog.count > 0);
					IF Sys.Call3(3,fd,0,0) # 0 THEN next := -1; EXIT END;
					IF found THEN
						i := 0; WHILE (i < count) & (Compare(modules[i],target.module) < 0) DO INC(i) END;
						IF (i = count) OR (Compare(modules[i],target.module) # 0) THEN
							IF count = LEN(modules) THEN KernelIO.ErrorLine("command module list limit exceeded"); next := -1; EXIT END;
							FOR j := count TO i+1 BY -1 DO modules[j] := modules[j-1] END;
							modules[i] := target.module; INC(count)
						END
					END
				END
			END
		END;
		RETURN Dir.Close(c) & (next >= 0)
	END Scan;
BEGIN
	count := 0; opened := FALSE;
	IF ~Scan(Names.Directory,FALSE) OR ((Paths.installed[0] # 0X) & ~Scan(Paths.installed,TRUE)) THEN
		IF ~quiet THEN KernelIO.ErrorLine("kernelcli: module directory scan failed") END; RETURN 1
	END;
	IF ~opened THEN
		IF ~quiet THEN KernelIO.ErrorLine("kernelcli: cannot open module directory:"); KernelIO.ErrorLine(Names.Directory) END; RETURN 1
	END;
	FOR i := 0 TO count-1 DO IF ~offer(modules[i]) THEN RETURN 1 END END;
	RETURN 0
END ModuleNames;

PROCEDURE Modules*(): SIGNED64;
VAR catalog: Catalog;
BEGIN NEW(catalog); IF catalog = NIL THEN RETURN 1 END; RETURN ModuleNames(catalog,Print,FALSE) END Modules;

END KernelCommandList.

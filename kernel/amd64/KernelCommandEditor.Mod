MODULE KernelCommandEditor;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Names := KernelCommandNames, B := KernelBuiltinNames, List := KernelCommandList, IO := KernelIO;

TYPE Line* = ARRAY 4096 OF CHAR;
	Editor* = OBJECT
	VAR catalog: List.Catalog; prefix, first: ARRAY 256 OF CHAR; matches, size: SIGNED32;
		PROCEDURE &Init*;
		BEGIN NEW(catalog) END Init;

		PROCEDURE Offer(CONST text: ARRAY OF CHAR): BOOLEAN;
		VAR i: SIGNED32;
		BEGIN
			i := 0; WHILE prefix[i] # 0X DO IF text[i] # prefix[i] THEN RETURN TRUE END; INC(i) END;
			INC(matches);
			IF matches = 1 THEN
				size := 0; WHILE text[size] # 0X DO first[size] := text[size]; INC(size) END; first[size] := 0X
			ELSE
				IF (matches = 2) & ((IO.WriteLine(1,"") # 0) OR (IO.WriteAll(1,first,size) # 0)) THEN RETURN FALSE END;
				WHILE text[i] # 0X DO INC(i) END;
				RETURN (IO.WriteAll(1,"  ",2) = 0) & (IO.WriteAll(1,text,i) = 0)
			END;
			RETURN TRUE
		END Offer;

		PROCEDURE Module(CONST name: ARRAY OF CHAR): BOOLEAN;
		VAR value: ARRAY 130 OF CHAR; i: SIGNED32;
		BEGIN
			IF Args.Matches(ADDRESS OF name[0],"KernelCopy") OR Args.Matches(ADDRESS OF name[0],"KernelObjects") OR
				Args.Matches(ADDRESS OF name[0],"KernelWC") THEN RETURN TRUE END;
			i := 0; WHILE name[i] # 0X DO value[i] := name[i]; INC(i) END;
			value[i] := '.'; value[i+1] := 0X; RETURN Offer(value)
		END Module;

		PROCEDURE ProcedureName(CONST text: ARRAY OF CHAR): BOOLEAN;
		VAR p: ADDRESS;
		BEGIN
			p := ADDRESS OF text[0]; IF Args.Matches(p,B.Copy) OR Args.Matches(p,B.WC) OR Args.Matches(p,B.Inspect) OR
				Args.Matches(p,B.Check) OR Args.Matches(p,B.Relocate) OR Args.Matches(p,B.Run) THEN RETURN TRUE END;
			RETURN Offer(text)
		END ProcedureName;

		(* Complete the first word of the simple-command grammar. As in
		   Shell.Complete, replace the whole word, preserving the line suffix. *)
		PROCEDURE Complete*(VAR line: Line; VAR len, cursor: SIGNED32): BOOLEAN;
		VAR start, end, i, dot, shift: SIGNED32; target: Names.Target; result: SIGNED64;
		BEGIN
			start := 0; WHILE (start < len) & (line[start] = ' ') DO INC(start) END;
			end := start; WHILE (end < len) & (line[end] # ' ') DO INC(end) END;
			IF (cursor < start) OR (cursor > end) OR (cursor-start >= LEN(prefix)) OR (catalog = NIL) THEN RETURN TRUE END;
			dot := -1; FOR i := start TO cursor-1 DO prefix[i-start] := line[i]; IF line[i] = '.' THEN dot := i-start END END;
			prefix[cursor-start] := 0X; matches := 0;
			IF dot < 0 THEN
				result := List.ModuleNames(catalog,Module,TRUE);
				IF ~Offer("KernelCopy.") OR ~Offer("KernelObjects.") OR ~Offer("KernelWC.") OR ~Offer("exit") OR ~Offer("quit") OR
					~Offer("--help") OR ~Offer("--modules") THEN RETURN FALSE END
			ELSE
				prefix[dot] := 0X;
				IF ~Names.Parse(ADDRESS OF prefix[0],target) OR (target.proc[0] # 0X) THEN RETURN TRUE END;
				prefix[dot] := '.'; result := List.Commands(catalog,target,ProcedureName,TRUE);
				IF ~Offer(B.Copy) OR ~Offer(B.WC) OR ~Offer(B.Inspect) OR ~Offer(B.Check) OR ~Offer(B.Relocate) OR ~Offer(B.Run) THEN RETURN FALSE END
			END;
			IF matches > 1 THEN RETURN IO.WriteLine(1,"") = 0 END;
			IF matches = 1 THEN
				shift := size-(end-start); IF len+shift >= LEN(line) THEN RETURN TRUE END;
				IF shift > 0 THEN FOR i := len TO end BY -1 DO line[i+shift] := line[i] END
				ELSIF shift < 0 THEN FOR i := end TO len DO line[i+shift] := line[i] END END;
				FOR i := 0 TO size-1 DO line[start+i] := first[i] END;
				INC(len,shift); cursor := start+size
			END;
			RETURN TRUE
		END Complete;
	END Editor;

END KernelCommandEditor.

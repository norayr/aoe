MODULE KernelCommandEditor;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Names := KernelCommandNames, B := KernelBuiltinNames, List := KernelCommandList, Aliases := KernelAliases,
	Paths := KernelPathCompletion, IO := KernelIO;

TYPE Line* = ARRAY 4096 OF CHAR;
	Editor* = OBJECT
	VAR catalog: List.Catalog; prefix, first: Line; matches, size: SIGNED32;
		history: ARRAY 64 OF Line; oldest, count, position: SIGNED32; draft: Line;
		PROCEDURE &Init*;
		BEGIN NEW(catalog) END Init;

		PROCEDURE Remember*(CONST line: Line);
		VAR slot: SIGNED32;
		BEGIN
			IF (count > 0) & Args.Matches(ADDRESS OF line[0],history[(oldest+count-1) MOD LEN(history)]) THEN RETURN END;
			slot := (oldest+count) MOD LEN(history); history[slot] := line;
			IF count = LEN(history) THEN oldest := (oldest+1) MOD LEN(history) ELSE INC(count) END
		END Remember;

		PROCEDURE BeginLine*;
		BEGIN position := count END BeginLine;

		PROCEDURE Recall*(older: BOOLEAN; VAR line: Line; VAR len,cursor: SIGNED32);
		BEGIN
			IF older THEN
				IF position = 0 THEN RETURN END;
				IF position = count THEN draft := line END; DEC(position)
			ELSE IF position = count THEN RETURN END; INC(position) END;
			IF position = count THEN line := draft ELSE line := history[(oldest+position) MOD LEN(history)] END;
			len := 0; WHILE line[len] # 0X DO INC(len) END; cursor := len
		END Recall;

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
				Args.Matches(ADDRESS OF name[0],"KernelWC") OR Args.Matches(ADDRESS OF name[0],"Shell") OR
				Args.Matches(ADDRESS OF name[0],"System") THEN RETURN TRUE END;
			i := 0; WHILE name[i] # 0X DO value[i] := name[i]; INC(i) END;
			value[i] := '.'; value[i+1] := 0X; RETURN Offer(value)
		END Module;

		PROCEDURE ProcedureName(CONST text: ARRAY OF CHAR): BOOLEAN;
		VAR p: ADDRESS;
		BEGIN
			p := ADDRESS OF text[0]; IF Args.Matches(p,B.Copy) OR Args.Matches(p,B.WC) OR Args.Matches(p,B.Inspect) OR
				Args.Matches(p,B.Check) OR Args.Matches(p,B.Relocate) OR Args.Matches(p,B.Run) OR
				Args.Matches(p,B.ShellCopy) OR Args.Matches(p,B.ShellHelp) OR Args.Matches(p,B.ShellVersion) OR Args.Matches(p,B.ShellClear) OR
			Args.Matches(p,B.ShowFile) OR Args.Matches(p,B.Show) OR Args.Matches(p,B.Ln) THEN RETURN TRUE END;
			RETURN Offer(text)
		END ProcedureName;

		(* Find the raw word range but collect its unquoted prefix up to the
		   cursor. Quoted and unquoted fragments are one operand in -c too. *)
		PROCEDURE Token(CONST line: Line; cursor: SIGNED32; VAR start,end: SIGNED32; VAR file: BOOLEAN);
		VAR i,n: SIGNED32; quote,ch: CHAR; word: BOOLEAN;
		BEGIN
			start := 0; n := 0; file := FALSE; word := FALSE; quote := 0X;
			FOR i := 0 TO cursor-1 DO
				ch := line[i];
				IF (quote = 0X) & ((ch = ' ') OR (ch = '<') OR (ch = '>') OR (ch = '|')) THEN
					IF ch = '|' THEN file := FALSE ELSIF word OR (ch # ' ') THEN file := TRUE END;
					word := FALSE; start := i+1; n := 0
				ELSE
					word := TRUE;
					IF (ch = quote) THEN quote := 0X
					ELSIF (quote = 0X) & ((ch = 22X) OR (ch = 27X)) THEN quote := ch
					ELSE prefix[n] := ch; INC(n) END
				END
			END;
			prefix[n] := 0X; end := cursor;
			WHILE (line[end] # 0X) & ((quote # 0X) OR ((line[end] # ' ') & (line[end] # '<') & (line[end] # '>') & (line[end] # '|'))) DO
				ch := line[end]; IF ch = quote THEN quote := 0X
				ELSIF (quote = 0X) & ((ch = 22X) OR (ch = 27X)) THEN quote := ch END; INC(end)
			END
		END Token;

		PROCEDURE Complete*(VAR line: Line; VAR len, cursor: SIGNED32; aliases: Aliases.Table): BOOLEAN;
			VAR start, end, i, dot, shift, back: SIGNED32; target: Names.Target; result: SIGNED64; file,dir,module: BOOLEAN; quote,ch: CHAR;
		BEGIN
			Token(line,cursor,start,end,file); matches := 0; back := 0;
			dot := -1; i := 0; WHILE prefix[i] # 0X DO IF prefix[i] = '.' THEN dot := i END; INC(i) END;
			IF file THEN IF ~Paths.Paths(prefix,Offer) THEN RETURN FALSE END
			ELSIF catalog = NIL THEN RETURN TRUE
			ELSIF dot < 0 THEN
				result := List.ModuleNames(catalog,Module,TRUE);
				IF ~Offer("KernelCopy.") OR ~Offer("KernelObjects.") OR ~Offer("KernelWC.") OR ~Offer("exit") OR ~Offer("quit") OR
					~Offer("wait") OR ~Offer("batch") OR ~Offer("alias") OR ~Offer("unalias") OR ~Offer("loadalias") OR ~Offer("savealias") OR ~Offer("source") OR ~Offer("Shell.") OR
					~Offer("System.") OR ~Offer("help") OR ~Offer("clear") OR ~Offer("version") OR ~Offer("--help") OR ~Offer("--modules") THEN RETURN FALSE END
			ELSE
				prefix[dot] := 0X;
				module := Names.Parse(ADDRESS OF prefix[0],target) & (target.proc[0] = 0X);
				prefix[dot] := '.'; IF module THEN result := List.Commands(catalog,target,ProcedureName,TRUE) END;
				IF ~Offer(B.Copy) OR ~Offer(B.WC) OR ~Offer(B.Inspect) OR ~Offer(B.Check) OR ~Offer(B.Relocate) OR ~Offer(B.Run) OR
					~Offer("Shell.Source") OR ~Offer("Shell.Wait") OR ~Offer("Shell.Alias") OR ~Offer("Shell.Unalias") OR
					~Offer("Shell.LoadAliases") OR ~Offer("Shell.SaveAliases") OR ~Offer("Shell.Start") OR ~Offer("Shell.RunFile") OR
					~Offer(B.ShellCopy) OR ~Offer(B.ShellHelp) OR ~Offer(B.ShellVersion) OR ~Offer(B.ShellClear) OR
					~Offer(B.ShowFile) OR ~Offer(B.Show) OR ~Offer(B.Ln) THEN RETURN FALSE END
			END;
			IF ~file & (aliases # NIL) & ~aliases.Names(Offer) THEN RETURN FALSE END;
			IF matches > 1 THEN RETURN IO.WriteLine(1,"") = 0 END;
			IF matches = 1 THEN
				IF file THEN
					quote := line[start]; IF (quote # 22X) & (quote # 27X) THEN quote := 0X END;
					i := 0; WHILE (quote = 0X) & (i < size) DO
						ch := first[i]; IF (ch = ' ') OR (ch = '|') OR (ch = '<') OR (ch = '>') OR (ch = '&') OR (ch = ';') THEN quote := 22X END; INC(i)
					END;
					IF quote # 0X THEN
						dir := first[size-1] = '/'; IF size+2 >= LEN(first) THEN RETURN TRUE END;
						FOR i := size-1 TO 0 BY -1 DO first[i+1] := first[i] END; first[0] := quote; INC(size);
						IF ~dir OR (end < len) THEN first[size] := quote; INC(size); IF dir THEN back := 1 END END
					END
				END;
				shift := size-(end-start); IF len+shift >= LEN(line) THEN RETURN TRUE END;
				IF shift > 0 THEN FOR i := len TO end BY -1 DO line[i+shift] := line[i] END
				ELSIF shift < 0 THEN FOR i := end TO len DO line[i+shift] := line[i] END END;
				FOR i := 0 TO size-1 DO line[start+i] := first[i] END;
				INC(len,shift); cursor := start+size-back
			END;
			RETURN TRUE
		END Complete;
	END Editor;

END KernelCommandEditor.

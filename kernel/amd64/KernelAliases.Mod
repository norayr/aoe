MODULE KernelAliases;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, Cmd := KernelCommandLine, List := KernelCommandList, IO := KernelIO;

CONST Limit = 64;
TYPE Name = ARRAY 128 OF CHAR;
	Entry = RECORD name: Name; value: ARRAY 4096 OF CHAR; parsed: Cmd.Storage END;
	Words* = RECORD decoded*, raw*: ARRAY Cmd.MaxWords OF ADDRESS END;

PROCEDURE Compare(CONST a,b: Name): SIGNED32;
VAR n: SIGNED32;
BEGIN n := 0; WHILE (a[n] # 0X) & (a[n] = b[n]) DO INC(n) END; RETURN ORD(a[n])-ORD(b[n]) END Compare;

TYPE
	Table* = OBJECT
	VAR entries: ARRAY Limit OF Entry;

		PROCEDURE Find(name: ADDRESS): SIGNED32;
		VAR i: SIGNED32;
		BEGIN
			FOR i := 0 TO LEN(entries)-1 DO
				IF (entries[i].name[0] # 0X) & Args.Matches(name,entries[i].name) THEN RETURN i END
			END;
			RETURN -1
		END Find;

		PROCEDURE Remove*(name: ADDRESS);
		VAR i: SIGNED32;
		BEGIN i := Find(name); IF i >= 0 THEN entries[i].name[0] := 0X END END Remove;

		PROCEDURE Names*(offer: List.Offer): BOOLEAN;
		VAR i: SIGNED32;
		BEGIN
			FOR i := 0 TO LEN(entries)-1 DO IF (entries[i].name[0] # 0X) & ~offer(entries[i].name) THEN RETURN FALSE END END;
			RETURN TRUE
		END Names;

		PROCEDURE Write*(fd: SIGNED32): BOOLEAN;
		VAR order: ARRAY Limit OF SIGNED32; i,j,n,count,slot: SIGNED32;
		BEGIN
			count := 0;
			FOR i := 0 TO LEN(entries)-1 DO
				IF entries[i].name[0] # 0X THEN
					j := count;
					WHILE (j > 0) & (Compare(entries[i].name,entries[order[j-1]].name) < 0) DO order[j] := order[j-1]; DEC(j) END;
					order[j] := i; INC(count)
				END
			END;
			FOR i := 0 TO count-1 DO
				slot := order[i]; n := 0; WHILE entries[slot].name[n] # 0X DO INC(n) END;
				IF (IO.WriteAll(fd,"alias ",6) # 0) OR (IO.WriteAll(fd,entries[slot].name,n) # 0) OR
					(IO.WriteAll(fd,"=",1) # 0) OR (IO.WriteLine(fd,entries[slot].value) # 0) THEN RETURN FALSE END
			END;
			RETURN TRUE
		END Write;

		(* Read the definition from the original tail so quotes on individual
		   operands survive. A single outer pair quotes the whole replacement. *)
		PROCEDURE Define*(line: ADDRESS): SIGNED64;
		VAR name: Name; value: ARRAY 4096 OF CHAR; parsed: Cmd.Storage; ch,quote: CHAR; i,n,k,slot: SIGNED32;
		BEGIN
			SYSTEM.GET(line,ch);
			WHILE (ch = ' ') OR (ch = 09X) DO INC(line); SYSTEM.GET(line,ch) END;
			IF ch = 0X THEN IF Write(1) THEN RETURN 0 ELSE RETURN 1 END END;
			n := 0;
			WHILE ((ch >= 'A') & (ch <= 'Z')) OR ((ch >= 'a') & (ch <= 'z')) OR (ch = '_') OR
				((n > 0) & (((ch >= '0') & (ch <= '9')) OR (ch = '.') OR (ch = '-'))) DO
				IF n = LEN(name)-1 THEN IO.ErrorLine("kernelcli: invalid alias name"); RETURN 2 END;
				name[n] := ch; INC(n); INC(line); SYSTEM.GET(line,ch)
			END;
			name[n] := 0X;
			IF (n = 0) OR Cmd.Stateful(ADDRESS OF name[0]) THEN IO.ErrorLine("kernelcli: invalid or reserved alias name"); RETURN 2 END;
			IF (ch = ' ') OR (ch = 09X) THEN
				REPEAT INC(line); SYSTEM.GET(line,ch) UNTIL (ch # ' ') & (ch # 09X);
				IF ch # 0X THEN IO.ErrorLine("kernelcli: use alias name=Module.Procedure [operands]"); RETURN 2 END
			END;
			IF ch = 0X THEN Remove(ADDRESS OF name[0]); RETURN 0 END;
			IF ch # '=' THEN IO.ErrorLine("kernelcli: use alias name=Module.Procedure [operands]"); RETURN 2 END;
			REPEAT INC(line); SYSTEM.GET(line,ch) UNTIL (ch # ' ') & (ch # 09X);
			n := 0; WHILE ch # 0X DO
				IF n = LEN(value)-1 THEN IO.ErrorLine("kernelcli: alias definition too long"); RETURN 2 END;
				value[n] := ch; INC(n); INC(line); SYSTEM.GET(line,ch)
			END;
			WHILE (n > 0) & ((value[n-1] = ' ') OR (value[n-1] = 09X)) DO DEC(n) END;
			value[n] := 0X;
			IF (n > 1) & ((value[0] = 22X) OR (value[0] = 27X)) THEN
				quote := value[0]; i := 1; WHILE (i < n) & (value[i] # quote) DO INC(i) END;
				IF i = n-1 THEN DEC(n,2); FOR i := 0 TO n-1 DO value[i] := value[i+1] END; value[n] := 0X END
			END;
			IF n = 0 THEN Remove(ADDRESS OF name[0]); RETURN 0 END;
			IF ~Cmd.Parse(ADDRESS OF value[0],parsed) THEN RETURN 2 END;
			IF (parsed.count # 1) OR parsed.background OR (parsed.stages[0].files.input # 0) OR (parsed.stages[0].files.output # 0) OR
				(Cmd.Stateful(parsed.stages[0].name) & ~Cmd.IsLegacy(parsed.stages[0].name)) OR Args.Matches(parsed.stages[0].name,"") THEN
				IO.ErrorLine("kernelcli: aliases replace command words, not operators or session commands"); RETURN 2
			END;
			slot := Find(ADDRESS OF name[0]);
			IF slot < 0 THEN
				k := 0; WHILE (k < LEN(entries)) & (entries[k].name[0] # 0X) DO INC(k) END;
				IF k = LEN(entries) THEN IO.ErrorLine("kernelcli: alias table full"); RETURN 1 END;
				slot := k
			END;
			(* Parse into the stable slot: all resulting pointers borrow it. *)
			entries[slot].value := value;
			IF ~Cmd.Parse(ADDRESS OF entries[slot].value[0],entries[slot].parsed) THEN RETURN 2 END;
			entries[slot].name := name; RETURN 0
		END Define;

		PROCEDURE ExpandStage(VAR stage: Cmd.Stage; VAR words: Words; VAR used: SIGNED32; limited: BOOLEAN): BOOLEAN;
		VAR chain: ARRAY Limit OF SIGNED32; depth,slot,i,j,first: SIGNED32;
			name: ADDRESS; seen: SET64; args,spelling: Args.List;
		BEGIN
				name := stage.name; seen := {}; depth := 0; slot := Find(name);
				IF slot < 0 THEN
					IF ~limited THEN RETURN TRUE END;
					IF stage.args.count >= LEN(words.decoded)-used THEN IO.ErrorLine("kernelcli: too many expanded words"); RETURN FALSE END;
					INC(used,1+SIGNED32(stage.args.count)); RETURN TRUE
				END;
				WHILE slot >= 0 DO
					IF slot IN seen THEN IO.ErrorLine("kernelcli: alias expansion cycle"); RETURN FALSE END;
					INCL(seen,slot); chain[depth] := slot; INC(depth);
					name := entries[slot].parsed.stages[0].name; slot := Find(name)
				END;
				IF used = LEN(words.decoded) THEN IO.ErrorLine("kernelcli: too many expanded words"); RETURN FALSE END;
				INC(used); first := used; (* count each command name toward the line limit *)
				FOR i := depth-1 TO -1 BY -1 DO
					IF i < 0 THEN args := stage.args; spelling := stage.spelling
					ELSE args := entries[chain[i]].parsed.stages[0].args; spelling := entries[chain[i]].parsed.stages[0].spelling END;
					IF args.count > LEN(words.decoded)-used THEN IO.ErrorLine("kernelcli: too many expanded words"); RETURN FALSE END;
					FOR j := 0 TO SIGNED32(args.count)-1 DO
						words.decoded[used] := Args.Item(args,j); words.raw[used] := Args.Item(spelling,j); INC(used)
					END
				END;
				stage.name := name; Args.WordRange(words.decoded,first,used-first,stage.args);
				Args.WordRange(words.raw,first,used-first,stage.spelling);
			RETURN TRUE
		END ExpandStage;

		PROCEDURE Expand*(VAR line: Cmd.Storage; VAR words: Words): BOOLEAN;
		VAR i,used: SIGNED32;
		BEGIN
			used := 0;
			FOR i := 0 TO line.count-1 DO IF ~ExpandStage(line.stages[i],words,used,TRUE) THEN RETURN FALSE END END;
			RETURN TRUE
		END Expand;

		PROCEDURE ExpandOne*(VAR stage: Cmd.Stage; VAR words: Words): BOOLEAN;
		VAR used: SIGNED32;
		BEGIN used := 0; RETURN ExpandStage(stage,words,used,FALSE) END ExpandOne;
	END Table;

END KernelAliases.

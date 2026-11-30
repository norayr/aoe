MODULE KernelPathCompletion;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Dir := LinuxAMD64Directories, List := KernelCommandList;

PROCEDURE Paths*(CONST prefix: ARRAY OF CHAR; offer: List.Offer): BOOLEAN;
VAR directory: Dir.Cursor; name: Dir.Filename; kind, ch: CHAR; value: ARRAY 4096 OF CHAR;
	i, split, n, entry: SIGNED32; usable, ok: BOOLEAN;
BEGIN
	split := 0; i := 0;
	WHILE prefix[i] # 0X DO IF prefix[i] = '/' THEN split := i+1 END; INC(i) END;
	IF split = 0 THEN value[0] := '.'; value[1] := 0X
	ELSE FOR i := 0 TO split-1 DO value[i] := prefix[i] END; value[split] := 0X END;
	IF ~Dir.Open(directory,value) THEN RETURN TRUE END;
	ok := TRUE;
	LOOP
		entry := Dir.Entry(directory,name,kind); IF entry <= 0 THEN EXIT END;
		usable := (name[0] # '.') OR ((prefix[split] = '.') & (name[1] # 0X) & ((name[1] # '.') OR (name[2] # 0X)));
		i := 0; WHILE usable & (prefix[split+i] # 0X) DO usable := prefix[split+i] = name[i]; INC(i) END;
		n := 0; WHILE usable & (name[n] # 0X) DO
			ch := name[n]; usable := (ch >= ' ') & (ch # 7FX) & (ch # 22X) & (ch # 27X); INC(n)
		END;
		IF usable & (split+n < LEN(value)) THEN
			FOR i := 0 TO n-1 DO value[split+i] := name[i] END; n := split+n;
			IF Dir.IsDirectory(directory,name,kind) THEN
				IF n+1 < LEN(value) THEN value[n] := '/'; INC(n) ELSE usable := FALSE END
			END;
			IF usable THEN value[n] := 0X; IF ~offer(value) THEN ok := FALSE; EXIT END END
		END
	END;
	RETURN Dir.Close(directory) & ok & (entry >= 0)
END Paths;

END KernelPathCompletion.

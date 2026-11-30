MODULE KernelShellIO;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, IO := KernelIO, Stream := KernelStreamCopy, Sys := LinuxAMD64Syscalls;

PROCEDURE Copy*(): SIGNED64;
BEGIN
	IF Stream.Copy(0,1) # 0 THEN IO.ErrorLine("Shell.Copy: copy failed"); RETURN 1 END;
	RETURN 0
END Copy;

PROCEDURE ShowFile*(CONST args: Args.List): SIGNED64;
VAR name: ADDRESS; fd, res, closed: SIGNED64;
BEGIN
	name := Args.Item(args,0); IF name = 0 THEN RETURN 0 END;
	REPEAT fd := Sys.Call6(257,-100,name,0,0,0,0) UNTIL fd # -4;
	IF fd < 0 THEN IO.ErrorLine("System.ShowFile: cannot open file"); RETURN 1 END;
	res := Stream.Copy(SIGNED32(fd),1); closed := Sys.Call3(3,fd,0,0);
	IF (res # 0) OR (closed # 0) THEN IO.ErrorLine("System.ShowFile: copy failed"); RETURN 1 END;
	RETURN 0
END ShowFile;

PROCEDURE Ln*(): SIGNED64;
VAR newline: ARRAY 2 OF CHAR;
BEGIN newline[0] := 0DX; newline[1] := 0AX; IF IO.WriteAll(1,newline,2) = 0 THEN RETURN 0 ELSE RETURN 1 END END Ln;

PROCEDURE Version*(): SIGNED64;
BEGIN IF IO.WriteAll(1,"aoe shell",9) # 0 THEN RETURN 1 END; RETURN Ln() END Version;

PROCEDURE Clear*(): SIGNED64;
VAR code: ARRAY 7 OF CHAR;
BEGIN
	code[0] := 1BX; code[1] := '['; code[2] := '2'; code[3] := 'J'; code[4] := 1BX; code[5] := '['; code[6] := 'H';
	IF IO.WriteAll(1,code,LEN(code)) = 0 THEN RETURN 0 ELSE RETURN 1 END
END Clear;

END KernelShellIO.

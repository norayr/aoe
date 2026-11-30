MODULE KernelPrompt;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Cmd := KernelCommandLine, R := KernelRedirection, E := KernelCommandEditor, IO := KernelIO, Sys := LinuxAMD64Syscalls;

TYPE Dispatch* = PROCEDURE(name: ADDRESS; CONST args: Args.List): SIGNED64;
	(* Linux amd64 kernel termios (TCGETS/TCSETS), not libc's struct. *)
	Term = RECORD input, output, control, local: SET32; discipline: CHAR; cc: ARRAY 19 OF CHAR END;

PROCEDURE Terminal(request: SIGNED32; VAR t: Term): SIGNED64;
VAR r: SIGNED64;
BEGIN REPEAT r := Sys.Call3(16,0,request,ADDRESS OF t) UNTIL r # -4; RETURN r END Terminal;

PROCEDURE Redraw(CONST line: E.Line; len, cursor: SIGNED32): BOOLEAN;
VAR i: SIGNED32; cr,esc: ARRAY 1 OF CHAR;
BEGIN
	cr[0] := 0DX; esc[0] := 1BX;
	IF (IO.WriteAll(1,cr,1) # 0) OR (IO.WriteAll(1,"> ",2) # 0) OR (IO.WriteAll(1,line,len) # 0) OR
		(IO.WriteAll(1,esc,1) # 0) OR (IO.WriteAll(1,"[K",2) # 0) THEN RETURN FALSE END;
	FOR i := cursor TO len-1 DO IF (IO.WriteAll(1,esc,1) # 0) OR (IO.WriteAll(1,"[D",2) # 0) THEN RETURN FALSE END END;
	RETURN TRUE
END Redraw;

(* 0 = submit, 1 = EOF, 2 = reject entire line, -1 = I/O error. Never read
   ahead into the input that belongs to the foreground command. *)
PROCEDURE Read(editor: E.Editor; tty: BOOLEAN; VAR line: E.Line): SIGNED32;
VAR key: ARRAY 1 OF CHAR; n: SIGNED64; cursor,len,i,escape: SIGNED32; overflow: BOOLEAN; ch: CHAR;
BEGIN
	len := 0; cursor := 0; escape := 0; overflow := FALSE; line[0] := 0X;
	IF tty THEN editor.BeginLine END;
	IF tty & (IO.WriteAll(1,"> ",2) # 0) THEN RETURN -1 END;
	LOOP
		n := IO.Read(0,key); IF n < 0 THEN RETURN -1 END;
		IF n = 0 THEN IF len = 0 THEN RETURN 1 END; EXIT END;
		ch := key[0]; IF (ch = 0AX) OR (ch = 0DX) THEN EXIT END;
		IF tty & (ch = 3X) THEN line[0] := 0X; overflow := FALSE; EXIT
		ELSIF tty & (ch = 4X) THEN IF len = 0 THEN IF IO.WriteLine(1,"") # 0 THEN RETURN -1 END; RETURN 1 END
		ELSIF tty & (escape # 0) THEN
			IF (escape = 1) & (ch = '[') THEN escape := 2
			ELSE
				IF escape = 2 THEN
					IF (ch = 'A') OR (ch = 'B') THEN editor.Recall(ch = 'A',line,len,cursor)
					ELSIF (ch = 'D') & (cursor > 0) THEN DEC(cursor) ELSIF (ch = 'C') & (cursor < len) THEN INC(cursor)
					ELSIF ch = 'H' THEN cursor := 0 ELSIF ch = 'F' THEN cursor := len END
				END;
				escape := 0
			END
		ELSIF tty & (ch = 1BX) THEN escape := 1
		ELSIF tty & (ch = 09X) THEN IF ~editor.Complete(line,len,cursor) THEN RETURN -1 END
		ELSIF tty & ((ch = 8X) OR (ch = 7FX)) THEN
			IF cursor > 0 THEN DEC(cursor); DEC(len); FOR i := cursor TO len DO line[i] := line[i+1] END END
		ELSIF (ch >= ' ') OR (~tty & (ch = 09X)) THEN
			IF len < LEN(line)-1 THEN
				FOR i := len TO cursor BY -1 DO line[i+1] := line[i] END;
				line[cursor] := ch; INC(len); INC(cursor)
			ELSE overflow := TRUE END
		ELSIF ~tty THEN overflow := TRUE END;
		IF tty & ~Redraw(line,len,cursor) THEN RETURN -1 END
	END;
	IF tty & (IO.WriteLine(1,"") # 0) THEN RETURN -1 END;
	IF overflow THEN IO.ErrorLine("kernelcli: invalid or overlong command line"); RETURN 2 END;
	RETURN 0
END Read;

(* The parent contains only the editor. Each synchronous foreground command
   inherits its descriptors; exit reclaims bootstrap allocations until the
   freestanding runtime has collection. There is no exec or hosted shell. *)
PROCEDURE Foreground(dispatch: Dispatch; name: ADDRESS; CONST args: Args.List; CONST files: R.Files): SIGNED64;
VAR pid, r: SIGNED64; status: SIGNED32;
BEGIN
	pid := Sys.Call3(57,0,0,0);
	IF pid = 0 THEN
		IF ~R.Apply(files) THEN Sys.ExitThread(1) END;
		Sys.ExitThread(dispatch(name,args))
	END;
	IF pid < 0 THEN IO.ErrorLine("kernelcli: fork failed"); RETURN 1 END;
	REPEAT r := Sys.Call6(61,pid,ADDRESS OF status,0,0,0,0) UNTIL r # -4;
	IF r # pid THEN RETURN 1 END;
	IF status MOD 128 # 0 THEN RETURN 128+status MOD 128 END;
	RETURN status DIV 256 MOD 256
END Foreground;

PROCEDURE Run*(dispatch: Dispatch): SIGNED64;
VAR saved,editing: Term; tty: BOOLEAN; editor: E.Editor; line: E.Line; state,i: SIGNED32;
	storage: Cmd.Storage; args: Args.List; name: ADDRESS; result,last: SIGNED64;
BEGIN
	tty := Terminal(5401H,saved) = 0; last := 0;
	IF tty THEN
		NEW(editor); IF editor = NIL THEN RETURN 1 END;
		editing := saved; editing.local := editing.local-{0,1,3,6,15}; EXCL(editing.input,10);
		editing.cc[6] := 1X; editing.cc[5] := 0X
	END;
	LOOP
		IF tty & (Terminal(5402H,editing) # 0) THEN RETURN 1 END;
		state := Read(editor,tty,line);
		IF tty & (Terminal(5402H,saved) # 0) THEN RETURN 1 END;
		IF state < 0 THEN RETURN 1 ELSIF state = 1 THEN RETURN last END;
		result := state;
		IF state = 0 THEN
			i := 0; WHILE (line[i] = ' ') OR (line[i] = 09X) DO INC(i) END;
			IF line[i] # 0X THEN
				IF tty THEN editor.Remember(line) END;
				IF Cmd.Parse(ADDRESS OF line[i],storage,args) THEN
					name := Args.Item(args,0); Args.SkipFirst(args);
					IF (args.count = 0) & (Args.Matches(name,"exit") OR Args.Matches(name,"quit")) THEN
						IF (storage.files.input = 0) & (storage.files.output = 0) THEN RETURN last END;
						IO.ErrorLine("kernelcli: exit takes no redirections"); result := 2
					ELSE result := Foreground(dispatch,name,args,storage.files) END
				ELSE result := 2 END
			END
		END;
		IF result # 0 THEN last := result; IF ~tty THEN RETURN last END END
	END
END Run;

END KernelPrompt.

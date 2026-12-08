MODULE KernelArguments;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Sys := LinuxAMD64Syscalls;

VAR count-: SIGNED64; argv: ADDRESS;

TYPE List* = RECORD count-: SIGNED64; items: ADDRESS END;

VAR current: List; operandOwner: SIGNED64;

(* Link this opening before the application entry. Linux places argc at
   the initial rsp, followed by argv pointers. Capture them before any call. *)
PROCEDURE {OPENING} Capture;
CODE
	MOV RAX, [RSP]
	MOV [count], RAX
	LEA RAX, [RSP + 8]
	MOV [argv], RAX
END Capture;

(* Upper bound for runtime frames on the entry stack, not for argv/envp. *)
PROCEDURE EntryStackTop*(): ADDRESS;
BEGIN
	IF argv = 0 THEN RETURN 0 END;
	RETURN argv-SIZEOF(ADDRESS)
END EntryStackTop;

(* Linux supplies the auxiliary vector just after the terminating envp word.
   This reads the initial stack only, never the active command's arguments. *)
PROCEDURE AuxValue*(key: SIGNED64): SIGNED64;
VAR at: ADDRESS; kind: SIGNED64; value: SIGNED64;
BEGIN
	IF argv = 0 THEN RETURN 0 END;
	at := argv+(count+1)*SIZEOF(ADDRESS);
	REPEAT SYSTEM.GET(at,value); INC(at,SIZEOF(ADDRESS)) UNTIL value = 0;
	LOOP
		SYSTEM.GET(at,kind);
		IF kind = 0 THEN RETURN 0 END;
		IF kind = key THEN SYSTEM.GET(at+SIZEOF(ADDRESS),value); RETURN value END;
		INC(at,2*SIZEOF(ADDRESS))
	END
END AuxValue;

(* Borrowed address of the original NUL-terminated byte string. Treat it as
   read-only. No concatenation, quote processing or fixed-size copy. *)
PROCEDURE At*(index: SIGNED64): ADDRESS;
VAR text: ADDRESS;
BEGIN
	IF (index < 0) OR (index >= count) THEN RETURN 0 END;
	SYSTEM.GET(argv + index*SIZEOF(ADDRESS), text);
	RETURN text
END At;

(* A command receives only its operands. The strings and pointer array stay
   on the original Linux stack; slicing does not allocate or modify argv. *)
PROCEDURE Slice*(first: SIGNED64; VAR args: List);
BEGIN
	IF (first < 0) OR (first >= count) THEN args.count := 0; args.items := 0
	ELSE args.count := count-first; args.items := argv + first*SIZEOF(ADDRESS) END
END Slice;

(* Borrow caller-owned, NUL-terminated words for the duration of dispatch. *)
PROCEDURE FromWords*(CONST words: ARRAY OF ADDRESS; count: SIGNED32; VAR args: List);
BEGIN WordRange(words,0,count,args) END FromWords;

PROCEDURE WordRange*(CONST words: ARRAY OF ADDRESS; first,count: SIGNED32; VAR args: List);
BEGIN
	ASSERT((first >= 0) & (first <= LEN(words)) & (count >= 0) & (count <= LEN(words)-first));
	args.count := count;
	IF count = 0 THEN args.items := 0 ELSE args.items := ADDRESS OF words[first] END
END WordRange;

PROCEDURE SkipFirst*(VAR args: List);
BEGIN IF args.count > 0 THEN DEC(args.count); INC(args.items, SIZEOF(ADDRESS)) END END SkipFirst;

PROCEDURE Item*(CONST args: List; index: SIGNED64): ADDRESS;
VAR text: ADDRESS;
BEGIN
	IF (index < 0) OR (index >= args.count) THEN RETURN 0 END;
	SYSTEM.GET(args.items + index*SIZEOF(ADDRESS), text); RETURN text
END Item;

(* Only the dispatch thread sees the current command's borrowed operands.
   An initializer's worker may overlap a swap; it must not read the List. *)
PROCEDURE CurrentItem*(index: SIGNED64): ADDRESS;
BEGIN
	IF Sys.Call0(186) # operandOwner THEN RETURN 0 END; (* gettid *)
	RETURN Item(current,index)
END CurrentItem;

(* Loader-only binding for a synchronous call. Not a resident export. *)
PROCEDURE Swap*(VAR args: List);
VAR previous: List;
BEGIN operandOwner := Sys.Call0(186); previous := current; current := args; args := previous END Swap;

PROCEDURE Matches*(text: ADDRESS; CONST literal: ARRAY OF CHAR): BOOLEAN;
VAR i: SIGNED64; ch: CHAR;
BEGIN
	IF text = 0 THEN RETURN FALSE END;
	FOR i := 0 TO LEN(literal)-1 DO
		SYSTEM.GET(text+i, ch);
		IF ch # literal[i] THEN RETURN FALSE END;
		IF ch = 0X THEN RETURN TRUE END
	END;
	RETURN FALSE
END Matches;

PROCEDURE MatchesPrefix*(text: ADDRESS; CONST prefix: ARRAY OF CHAR): BOOLEAN;
VAR i: SIGNED32; ch: CHAR;
BEGIN
	IF text = 0 THEN RETURN FALSE END;
	i := 0;
	WHILE (i < LEN(prefix)) & (prefix[i] # 0X) DO
		SYSTEM.GET(text+i,ch); IF ch # prefix[i] THEN RETURN FALSE END; INC(i)
	END;
	RETURN TRUE
END MatchesPrefix;

END KernelArguments.

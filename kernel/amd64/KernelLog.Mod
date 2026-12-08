MODULE KernelLog;
(* SPDX-License-Identifier: GPL-3.0-only *)
(* Stderr subset of A2's KernelLog, Pieter Muller, ETH Zurich (2001).
   Decimal formatting follows source/KernelLog.Mod. *)

IMPORT KernelIO, M := KernelMutexes, Sys := LinuxAMD64Syscalls;

VAR mutex: M.Mutex;

(* Native A2 Streams.Sender signature for compiler diagnostics. *)
PROCEDURE Send*(CONST buf: ARRAY OF CHAR; ofs,len: SIZE; propagate: BOOLEAN; VAR res: INTEGER);
VAR n: SIGNED64;
BEGIN
	IF (ofs < 0) OR (ofs > LEN(buf)) OR (len < 0) OR (len > LEN(buf)-ofs) THEN res := -22; RETURN END;
	n := 0; WHILE (n < len) & (buf[ofs+n] # 0X) DO INC(n) END;
	res := INTEGER(KernelIO.WriteRange(2,buf,ofs,n))
END Send;

PROCEDURE String*(CONST text: ARRAY OF CHAR);
VAR n,result: SIGNED64;
BEGIN
	n := 0; WHILE (n < LEN(text)) & (text[n] # 0X) DO INC(n) END;
	result := KernelIO.WriteAll(2,text,n)
END String;

PROCEDURE Char*(ch: CHAR);
VAR byte: ARRAY 1 OF CHAR; result: SIGNED64;
BEGIN byte[0] := ch; result := KernelIO.WriteAll(2,byte,1) END Char;

PROCEDURE Ln*;
BEGIN Char(0DX); Char(0AX) END Ln;

(* INTEGER is the native A2 KernelLog.Int signature. *)
PROCEDURE Int*(x: SIGNED64; w: INTEGER);
VAR digits: ARRAY 21 OF CHAR; n: SIGNED32; magnitude: SIGNED64;
BEGIN
	IF x = MIN(SIGNED64) THEN
		WHILE w > 20 DO Char(' '); DEC(w) END;
		String('-9223372036854775808'); RETURN
	END;
	magnitude := ABS(x); n := 0;
	REPEAT
		digits[n] := CHR(magnitude MOD 10+30H); magnitude := magnitude DIV 10; INC(n)
	UNTIL magnitude = 0;
	IF x < 0 THEN INC(n); digits[n-1] := '-' END;
	WHILE w > n DO Char(' '); DEC(w) END;
	REPEAT DEC(n); Char(digits[n]) UNTIL n = 0
END Int;

PROCEDURE Size*(x: SIZE);
BEGIN Int(x,0) END Size;

(* Negative widths select low digits and zero padding, as in A2 KernelLog. *)
PROCEDURE Hex*(x: SIGNED64; width: SIGNED32);
VAR digits: ARRAY 16 OF CHAR; digit,n,limit: SIGNED32; pad: CHAR;
BEGIN
	limit := LEN(digits); pad := ' ';
	IF width < 0 THEN width := -MAX(width,-MAX(SIGNED32)); limit := MIN(width,limit); pad := '0' END;
	n := 0;
	REPEAT
		digit := SIGNED32(x MOD 16);
		IF digit < 10 THEN digits[n] := CHR(ORD('0')+digit)
		ELSE digits[n] := CHR(ORD('A')+digit-10) END;
		x := x DIV 16; INC(n)
	UNTIL (x = 0) OR (n = limit);
	WHILE width > n DO Char(pad); DEC(width) END;
	REPEAT DEC(n); Char(digits[n]) UNTIL n = 0
END Hex;

(* TRACE emits a group bracketed by these two procedures. Like A2's hosted
   KernelLog, keep each group together without allocating formatting state. *)
PROCEDURE Enter*;
BEGIN
	IF M.Lock(mutex) # 0 THEN HALT(111) END;
	String('{tid='); Int(Sys.Call0(186),0); Char(' ')
END Enter;

PROCEDURE Exit*;
BEGIN
	Char('}'); Ln;
	IF M.Unlock(mutex) # 0 THEN HALT(111) END
END Exit;

END KernelLog.

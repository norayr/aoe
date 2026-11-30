MODULE KernelObjectHeaders;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT KernelIO;

(* Bounded, read-only subset of ObjectFile.PoolMap and ReadNameList. Size
   limits are inspector limits, not changes to the FoxOFB v8 format. *)
CONST PoolBytes = 32768; PoolEntries = 2048; MaxNames = 256;
TYPE Reader* = RECORD fd: SIGNED32; buf: ARRAY 4096 OF CHAR; pos, end: SIGNED32; eof-: BOOLEAN END;
	Name* = ARRAY 8 OF SIGNED32;
	Names* = RECORD count-: SIGNED32; entry-: ARRAY MaxNames OF Name END;
	Header* = RECORD
		offers-, requires-: Names;
		pool: ARRAY PoolBytes OF CHAR; offset: ARRAY PoolEntries+1 OF SIGNED32; entries-: SIGNED32
	END;

PROCEDURE Open*(VAR r: Reader; fd: SIGNED32);
BEGIN r.fd := fd; r.pos := 0; r.end := 0; r.eof := FALSE END Open;

PROCEDURE Byte*(VAR r: Reader; VAR ch: CHAR): BOOLEAN;
VAR n: SIGNED64;
BEGIN
	IF r.pos = r.end THEN
		n := KernelIO.Read(r.fd,r.buf); IF n <= 0 THEN r.eof := n = 0; RETURN FALSE END;
		r.pos := 0; r.end := SIGNED32(n)
	END;
	ch := r.buf[r.pos]; INC(r.pos); RETURN TRUE
END Byte;

(* Header counts and indices are small nonnegative RawNums; the only
   negative value we need is the canonical -1 name terminator. *)
PROCEDURE Number(VAR r: Reader; VAR value: SIGNED32): BOOLEAN;
VAR ch: CHAR; scale: SIGNED32;
BEGIN
	value := 0; scale := 1;
	LOOP
		IF ~Byte(r,ch) THEN RETURN FALSE END;
		IF ch < 80X THEN
			IF ch < 40X THEN INC(value, ORD(ch)*scale); RETURN TRUE END;
			IF (scale = 1) & (ch = 7FX) THEN value := -1; RETURN TRUE END;
			RETURN FALSE
		END;
		IF scale >= 128*128 THEN RETURN FALSE END;
		INC(value, (ORD(ch)-128)*scale); scale := scale*128
	END
END Number;

PROCEDURE ReadName*(VAR r: Reader; entries: SIGNED32; VAR name: Name): BOOLEAN;
VAR j, index: SIGNED32;
BEGIN
	FOR j := 0 TO LEN(name)-1 DO
		IF ~Number(r,index) THEN RETURN FALSE END;
		name[j] := index;
		IF index = -1 THEN RETURN j > 0 END;
		IF (index < 1) OR (index > entries) THEN RETURN FALSE END
	END;
	RETURN TRUE
END ReadName;

PROCEDURE List(VAR r: Reader; entries: SIGNED32; VAR names: Names): BOOLEAN;
VAR i: SIGNED32;
BEGIN
	IF ~Number(r,names.count) OR (names.count < 0) OR (names.count > MaxNames) THEN RETURN FALSE END;
	FOR i := 0 TO names.count-1 DO IF ~ReadName(r,entries,names.entry[i]) THEN RETURN FALSE END END;
	RETURN TRUE
END List;

PROCEDURE Expect(VAR r: Reader; CONST text: ARRAY OF CHAR): BOOLEAN;
VAR i: SIGNED64; ch: CHAR;
BEGIN
	FOR i := 0 TO LEN(text)-2 DO IF ~Byte(r,ch) OR (ch # text[i]) THEN RETURN FALSE END END;
	RETURN TRUE
END Expect;

PROCEDURE Read*(VAR r: Reader; VAR h: Header): BOOLEAN;
VAR ch: CHAR; used: SIGNED32;
BEGIN
	IF ~Expect(r,"FoxOFB v8.") THEN RETURN FALSE END;
	used := 0; h.entries := 0;
	LOOP
		IF ~Byte(r,ch) THEN RETURN FALSE END;
		IF ch = 0X THEN EXIT END;
		IF h.entries = PoolEntries THEN RETURN FALSE END;
		INC(h.entries); h.offset[h.entries] := used;
		LOOP
			IF used = PoolBytes THEN RETURN FALSE END;
			h.pool[used] := ch; INC(used);
			IF ch = 0X THEN EXIT END;
			IF ~Byte(r,ch) THEN RETURN FALSE END
		END
	END;
	RETURN List(r,h.entries,h.offers) & List(r,h.entries,h.requires)
END Read;

(* Compare a single pool entry without flattening a segmented symbol name. *)
PROCEDURE SegmentIs*(CONST h: Header; index: SIGNED32; CONST value: ARRAY OF CHAR): BOOLEAN;
VAR p, i: SIGNED32;
BEGIN
	IF (index < 1) OR (index > h.entries) THEN RETURN FALSE END;
	p := h.offset[index]; i := 0;
	WHILE (i < LEN(value)) & (h.pool[p+i] = value[i]) DO
		IF value[i] = 0X THEN RETURN TRUE END; INC(i)
	END;
	RETURN FALSE
END SegmentIs;

PROCEDURE Offers*(CONST h: Header; CONST module: ARRAY OF CHAR): BOOLEAN;
BEGIN RETURN (h.offers.count = 1) & (h.offers.entry[0][1] = -1) & SegmentIs(h,h.offers.entry[0][0],module) END Offers;

PROCEDURE JoinName*(CONST h: Header; CONST name: Name; separator: CHAR; VAR text: ARRAY OF CHAR): BOOLEAN;
VAR i, p, n, index: SIGNED32;
BEGIN
	n := 0;
	i := 0; WHILE (i < LEN(name)) & (name[i] # -1) DO
		index := name[i];
		IF (index < 1) OR (index > h.entries) THEN RETURN FALSE END;
		IF i > 0 THEN IF n+1 >= LEN(text) THEN RETURN FALSE END; text[n] := separator; INC(n) END;
		p := h.offset[index];
		WHILE h.pool[p] # 0X DO
			IF (n+1 >= LEN(text)) OR (h.pool[p] < ' ') OR (h.pool[p] = 7FX) THEN RETURN FALSE END;
			text[n] := h.pool[p]; INC(n); INC(p)
		END;
		INC(i)
	END;
	IF n >= LEN(text) THEN RETURN FALSE END; text[n] := 0X; RETURN TRUE
END JoinName;

PROCEDURE Format*(CONST h: Header; CONST name: Name; VAR text: ARRAY OF CHAR): BOOLEAN;
BEGIN RETURN JoinName(h,name,'.',text)
END Format;

END KernelObjectHeaders.

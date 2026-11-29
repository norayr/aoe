MODULE KernelObjectSections;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT H := KernelObjectHeaders;

(* Streaming inspection of byte-addressed FoxOFB v8 sections. A visitor may
   see a prefix before a later error; never use these events to execute code. *)
CONST Section* = 0; Alias* = 1; Reference* = 2;
TYPE Visit* = PROCEDURE {DELEGATE}(kind: SIGNED32; CONST h: H.Header; CONST name: H.Name; fingerprint: SIGNED64): BOOLEAN;

PROCEDURE RawNum(VAR r: H.Reader; VAR x: SIGNED64): BOOLEAN;
VAR ch: CHAR; shift: SIGNED32; digit: SIGNED64;
BEGIN
	x := 0; shift := 0;
	LOOP
		IF ~H.Byte(r,ch) THEN RETURN FALSE END;
		IF (shift = 63) & (ch # 0X) & (ch # 7FX) THEN RETURN FALSE END;
		digit := ORD(ch) MOD 128;
		IF ch < 80X THEN
			IF ch >= 40X THEN DEC(digit,128) END;
			INC(x,LSH(digit,shift)); RETURN TRUE
		END;
		INC(x,LSH(digit,shift)); INC(shift,7)
	END
END RawNum;

PROCEDURE Between(VAR r: H.Reader; low, high: SIGNED64; VAR x: SIGNED64): BOOLEAN;
BEGIN RETURN RawNum(r,x) & (low <= x) & (x <= high) END Between;

PROCEDURE Identifier(VAR r: H.Reader; CONST h: H.Header; kind: SIGNED32; visit: Visit): BOOLEAN;
VAR name: H.Name; fp: SIGNED64;
BEGIN RETURN H.ReadName(r,h.entries,name) & RawNum(r,fp) & visit(kind,h,name,fp) END Identifier;

PROCEDURE Fixup(VAR r: H.Reader; CONST h: H.Header; size: SIGNED64; visit: Visit): BOOLEAN;
VAR x, fields, patches, i, bit, width, first, last, lo, hi, at: SIGNED64;
BEGIN
	IF ~Identifier(r,h,Reference,visit) OR ~Between(r,0,1,x) OR ~Between(r,0,63,x) OR
		~Between(r,1,64,fields) THEN RETURN FALSE END;
	FOR i := 1 TO fields DO
		IF ~Between(r,MIN(SIGNED32),MAX(SIGNED32),bit) OR ~Between(r,-64,64,width) OR (width = 0) THEN RETURN FALSE END;
		IF width > 0 THEN first := bit; last := bit+width-1 ELSE first := bit+width+1; last := bit END;
		IF (i = 1) OR (first < lo) THEN lo := first END;
		IF (i = 1) OR (last > hi) THEN hi := last END
	END;
	IF ~Between(r,1,1048576,patches) THEN RETURN FALSE END;
	FOR i := 1 TO patches DO
		IF ~RawNum(r,x) OR ~Between(r,0,size,at) OR (at*8+lo < 0) OR (at*8+hi >= size*8) THEN RETURN FALSE END
	END;
	RETURN TRUE
END Fixup;

PROCEDURE ReadOne(VAR r: H.Reader; CONST h: H.Header; visit: Visit): BOOLEAN;
VAR kind, fp, reloc, alignment, x, size, aliases, fixups, i, length, offset, end: SIGNED64;
	name: H.Name; ch: CHAR;
BEGIN
	IF ~Between(r,0,6,kind) OR ~H.ReadName(r,h.entries,name) OR ~RawNum(r,fp) OR ~Between(r,8,8,x) OR
		~Between(r,0,1,reloc) OR ~Between(r,0,MAX(SIGNED64),alignment) OR ~Between(r,0,1048576,aliases) OR
		~Between(r,0,1048576,fixups) OR ~Between(r,0,MAX(SIGNED32),size) THEN RETURN FALSE END;
	IF H.SegmentIs(h,name[1],"@KernelABI") & ((kind # 6) OR (reloc # 0) OR (size # 0) OR
		(aliases # 0) OR (fixups # 0)) THEN RETURN FALSE END;
	IF ~visit(Section,h,name,fp) THEN RETURN FALSE END;
	FOR i := 1 TO aliases DO
		IF ~Identifier(r,h,Alias,visit) OR ~Between(r,0,size,x) THEN RETURN FALSE END
	END;
	FOR i := 1 TO fixups DO IF ~Fixup(r,h,size,visit) THEN RETURN FALSE END END;
	end := 0;
	LOOP
		IF ~Between(r,0,size,length) THEN RETURN FALSE END;
		IF length = 0 THEN RETURN TRUE END;
		IF ~Between(r,end,size-length,offset) THEN RETURN FALSE END;
		FOR i := 1 TO length DO IF ~H.Byte(r,ch) THEN RETURN FALSE END END;
		end := offset+length
	END
END ReadOne;

PROCEDURE Read*(VAR r: H.Reader; CONST h: H.Header; visit: Visit): BOOLEAN;
VAR ch: CHAR;
BEGIN
	WHILE H.Byte(r,ch) DO
		IF (ch # 1X) OR ~ReadOne(r,h,visit) THEN RETURN FALSE END
	END;
	RETURN r.eof
END Read;

END KernelObjectSections.

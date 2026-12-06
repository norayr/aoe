#IF KERNEL_ELF THEN
MODULE KernelELF64;
#ELSE
MODULE LinuxAMD64ELF;
#END
(* SPDX-License-Identifier: GPL-3.0-only *)
(* Linux ELF64 layout factored from aoe's A2 Linker.Mod. *)

IMPORT BitSets, O := ObjectFile, Streams;

CONST Page* = 4096; Header = 64; Phdr = 56; HeaderEnd = Header+3*Phdr;
	MaxOffset = MAX(SIGNED64) DIV 8;

TYPE Layout* = RECORD
	base,rxEnd,rxCursor,rwStart,rwCursor: SIGNED64;
	entry-: SIGNED64; valid: BOOLEAN
END;

PROCEDURE Init*(VAR l: Layout; base: SIGNED64);
BEGIN
	l.base := base; l.rxEnd := HeaderEnd; l.rxCursor := HeaderEnd;
	l.rwStart := 0; l.rwCursor := 0; l.entry := 0;
	l.valid := (base > 0) & (base MOD Page = 0) & (base <= MAX(SIGNED64)-MaxOffset)
END Init;

PROCEDURE Size(CONST section: O.Section): SIGNED64;
VAR bits: SIGNED64;
BEGIN
	IF section.fixed OR (section.unit # 8) OR (section.bits = NIL) OR (section.alignment < 0) THEN RETURN -1 END;
	IF (section.alignment > 0) & (Page MOD section.alignment # 0) THEN RETURN -1 END;
	bits := section.bits.GetSize();
	IF (bits < 0) OR (bits MOD 8 # 0) THEN RETURN -1 END;
	RETURN bits DIV 8
END Size;

PROCEDURE Align(at,alignment: SIGNED64): SIGNED64;
BEGIN IF alignment > 0 THEN INC(at,(-at) MOD alignment) END; RETURN at END Align;

(* Reserve space for RX first. The generic linker calls Preallocate on all
   used sections before Place, so RW placement is independent of order. *)
PROCEDURE Preallocate*(VAR l: Layout; CONST section: O.Section);
VAR bytes,at: SIGNED64;
BEGIN
	IF ~l.valid THEN RETURN END;
	bytes := Size(section); IF bytes < 0 THEN l.valid := FALSE; RETURN END;
	IF section.type # O.Data THEN
		at := Align(l.rxEnd,section.alignment);
		IF bytes > MaxOffset-Page-at THEN l.valid := FALSE ELSE l.rxEnd := at+bytes END
	END
END Preallocate;

(* Return the byte offset, or -1 for an unsupported layout. *)
PROCEDURE Place*(VAR l: Layout; CONST section: O.Section): SIGNED64;
VAR at,bytes: SIGNED64;
BEGIN
	IF ~l.valid THEN RETURN -1 END;
	bytes := Size(section); IF bytes < 0 THEN RETURN -1 END;
	IF l.rwStart = 0 THEN l.rwStart := Align(l.rxEnd,Page); l.rwCursor := l.rwStart END;
	IF section.type = O.Data THEN
		at := Align(l.rwCursor,section.alignment);
		IF bytes > MaxOffset-at THEN RETURN -1 END;
		l.rwCursor := at+bytes
	ELSE
		at := Align(l.rxCursor,section.alignment);
		IF bytes > l.rxEnd-at THEN RETURN -1 END;
		l.rxCursor := at+bytes
	END;
	IF (section.type = O.EntryCode) & (l.entry = 0) & (bytes > 0) THEN l.entry := l.base+at END;
	RETURN at
END Place;

PROCEDURE Write*(CONST l: Layout; bits: BitSets.BitSet; writer: Streams.Writer);
VAR i,fileEnd: SIGNED64;
	PROCEDURE Segment(kind,flags: SIGNED32; offset,address,bytes,alignment: SIGNED64);
	BEGIN
		writer.RawInt32(kind); writer.RawInt32(flags); writer.RawInt64(offset);
		writer.RawInt64(address); writer.RawInt64(address); writer.RawInt64(bytes);
		writer.RawInt64(bytes); writer.RawInt64(alignment)
	END Segment;
BEGIN
	fileEnd := bits.GetSize() DIV 8;
	writer.Char(7FX); writer.String('ELF'); writer.Char(2X); writer.Char(1X); writer.Char(1X);
	FOR i := 7 TO 15 DO writer.Char(0X) END;
	writer.RawInt16(2); writer.RawInt16(62); writer.RawInt32(1);
	writer.RawInt64(l.entry); writer.RawInt64(Header); writer.RawInt64(0); writer.RawInt32(0);
	writer.RawInt16(Header); writer.RawInt16(Phdr); writer.RawInt16(3);
	writer.RawInt16(0); writer.RawInt16(0); writer.RawInt16(0);
	Segment(1,5,0,l.base,l.rxEnd,Page);
	IF l.rwCursor > l.rwStart THEN Segment(1,6,l.rwStart,l.base+l.rwStart,l.rwCursor-l.rwStart,Page)
	ELSE Segment(0,0,0,0,0,0) END;
	Segment(6474E551H,6,0,0,0,16); (* PT_GNU_STACK, no execute *)
	FOR i := HeaderEnd TO fileEnd-1 DO writer.Char(CHR(bits.GetBits(i*8,8))) END
END Write;

END
#IF KERNEL_ELF THEN
KernelELF64
#ELSE
LinuxAMD64ELF
#END
.

MODULE NativeLinkProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, BitSets, Diagnostics, F := LinuxAMD64Files, FS := KernelFileStreams,
	L := GenericLinker, O := ObjectFile, S := Streams, Sys := LinuxAMD64Syscalls;

CONST Base = 08048000H;

(* Byte-addressed raw placement for this probe, based on the A2 Linker.Mod
   Arrangement contract. GenericLinker performs all symbol resolution and patching. *)
TYPE Image = OBJECT (L.Arrangement)
	VAR bits: BitSets.BitSet;

	PROCEDURE & Init;
	BEGIN NEW(bits,0) END Init;

	PROCEDURE Allocate*(CONST section: O.Section): L.Address;
	VAR at,align,bytes: SIGNED64;
	BEGIN
		IF section.fixed OR (section.unit # 8) OR (section.bits.GetSize() MOD 8 # 0) THEN RETURN L.InvalidAddress END;
		at := bits.GetSize() DIV 8; align := section.alignment;
		IF align > 0 THEN INC(at,(-at) MOD align) END;
		bytes := section.bits.GetSize() DIV 8;
		bits.Resize((at+bytes)*8);
		BitSets.CopyBits(section.bits,0,bits,at*8,bytes*8);
		RETURN Base+at
	END Allocate;

	PROCEDURE Patch*(pos,value: L.Address; offset,bits,unit: O.Bits);
	BEGIN SELF.bits.SetBits((pos-Base)*unit+offset,bits,value) END Patch;

	PROCEDURE Write(writer: S.Writer);
	VAR i: SIGNED64;
	BEGIN
		FOR i := 0 TO bits.GetSize() DIV 8-1 DO writer.Char(CHR(bits.GetBits(i*8,8))) END;
		writer.Update
	END Write;
END Image;

PROCEDURE Load(linker: L.Linker; CONST path: ARRAY OF CHAR): BOOLEAN;
VAR fd,c: SIGNED64; reader: FS.Reader;
BEGIN
	fd := F.Open(path,F.ReadOnly+F.CloseOnExec,0);
	IF fd < 0 THEN RETURN FALSE END;
	NEW(reader,SIGNED32(fd),0);
	IF reader # NIL THEN L.Load(reader,linker); linker.EnterBlocks END;
	c := F.Close(SIGNED32(fd));
	RETURN (reader # NIL) & (c = 0) & ~linker.error
END Load;

PROCEDURE Check(): SIGNED32;
VAR image: Image; linker: L.Linker; diag: Diagnostics.DiagnosticsList; writer: FS.Writer; fd: SIGNED64;
BEGIN
	NEW(image); NEW(diag); NEW(linker,diag,NIL,L.UseAll,image,image);
	IF (image = NIL) OR (diag = NIL) OR (linker = NIL) THEN RETURN 1 END;
	IF (Args.count > 1) & ~Load(linker,'obj/amd64/Measure.Obj') THEN RETURN 2 END;
	IF ~Load(linker,'obj/amd64/KernelPlugin.Obj') THEN RETURN 3 END;
	linker.Link;
	IF linker.error THEN RETURN 4 END;
	fd := F.Open('native.raw',F.ReadWrite+F.Create+F.Exclusive+F.CloseOnExec,180H);
	IF fd < 0 THEN RETURN 5 END;
	NEW(writer,SIGNED32(fd),0); IF writer = NIL THEN RETURN 6 END;
	image.Write(writer);
	IF (F.Close(SIGNED32(fd)) # 0) OR (writer.res # S.Ok) THEN RETURN 7 END;
	RETURN 0
END Check;

BEGIN Sys.ExitThread(Check()) END NativeLinkProbe.

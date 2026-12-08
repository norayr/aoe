MODULE KernelLinker;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, BitSets, Diagnostics, L := GenericLinker,
	ELF := KernelELF64, F := LinuxAMD64Files, FS := KernelFileStreams,
	Out := KernelFileOutput, O := ObjectFile, StringPool, S := Streams, Paths := KernelObjectPaths;

CONST Base = 08048000H; MaxDepth = 128;
TYPE Name = ARRAY 128 OF CHAR;
	Path* = ARRAY 4096 OF CHAR;
	Options* = RECORD directory*,output*: Path; executable*,searchInstalled*: BOOLEAN END;

PROCEDURE Defaults*(VAR options: Options);
BEGIN
	options.directory := 'obj/amd64/'; options.output := '';
	options.executable := TRUE; options.searchInstalled := TRUE
END Defaults;

TYPE Image = OBJECT (L.Arrangement)
	VAR bits: BitSets.BitSet; layout: ELF.Layout;

	PROCEDURE & Init;
	BEGIN NEW(bits,0); ELF.Init(layout,Base) END Init;

	PROCEDURE Preallocate*(CONST section: O.Section);
	BEGIN ELF.Preallocate(layout,section) END Preallocate;

	PROCEDURE Allocate*(CONST section: O.Section): L.Address;
	VAR at,bytes: SIGNED64;
	BEGIN
		at := ELF.Place(layout,section);
		IF at < 0 THEN RETURN L.InvalidAddress END;
		bytes := section.bits.GetSize();
		IF at*8+bytes > bits.GetSize() THEN bits.Resize(at*8+bytes) END;
		BitSets.CopyBits(section.bits,0,bits,at*8,bytes);
		RETURN Base+at
	END Allocate;

	PROCEDURE Patch*(pos,value: L.Address; offset,bits,unit: O.Bits);
	BEGIN SELF.bits.SetBits((pos-Base)*unit+offset,bits,value) END Patch;

	PROCEDURE Save(CONST path: Path; executable: BOOLEAN; linker: L.Linker): BOOLEAN;
	VAR output: Out.Output; writer: FS.Writer; status: SIGNED64; mode: UNSIGNED32;
	BEGIN
		IF layout.entry = 0 THEN linker.Error(path,'missing opening procedure'); RETURN FALSE END;
		IF executable THEN mode := 1EDH ELSE mode := 1B6H END; (* 0755 or 0666, filtered by umask *)
		IF Out.Begin(output,path,mode) # 0 THEN linker.Error(path,'cannot create output'); RETURN FALSE END;
		NEW(writer,Out.Descriptor(output),0);
		IF writer # NIL THEN ELF.Write(layout,bits,writer); writer.Update END;
		IF (writer = NIL) OR (writer.res # S.Ok) THEN
			status := Out.Abort(output); linker.Error(path,'cannot write output'); RETURN FALSE
		END;
		IF Out.Commit(output) # 0 THEN linker.Error(path,'cannot publish output'); RETURN FALSE END;
		RETURN TRUE
	END Save;
END Image;

(* Parse trusted FoxOFB v8 inputs using the native A2 reader. The marker is
   checked on each object, independent of symbol-reference fingerprints. *)
TYPE Loader = OBJECT (L.Linker)
	VAR owner,tag,abi,abiV1,abiV2: SIGNED64; tagged: BOOLEAN;

	PROCEDURE Expect(module: SIGNED64);
	BEGIN
		owner := module; tag := StringPool.GetIndex1('@KernelABI');
		abiV1 := StringPool.GetIndex1('linux-amd64-v1'); abiV2 := StringPool.GetIndex1('linux-amd64-v2'); tagged := FALSE
	END Expect;

	PROCEDURE AddSection*(CONST section: O.Section);
	VAR version: SIGNED64;
	BEGIN
		IF section.identifier.name[1] = tag THEN
			version := section.identifier.name[2];
			IF tagged OR (section.identifier.name[0] # owner) OR ((version # abiV1) & (version # abiV2)) OR
				(section.identifier.name[3] # -1) OR (section.type # O.Const) OR section.fixed OR
				(section.unit # 8) OR (section.bits.GetSize() # 0) OR (section.aliases # 0) OR (section.fixups # 0) THEN
				Error('object','incompatible kernel ABI marker'); RETURN
			END;
			IF abi = 0 THEN abi := version
			ELSIF abi # version THEN Error('object','mixed kernel ABI markers'); RETURN END;
			tagged := TRUE
		END;
		AddSection^(section)
	END AddSection;
END Loader;

PROCEDURE Identifier(CONST text: ARRAY OF CHAR): BOOLEAN;
VAR i: SIGNED32; ch: CHAR; first,qualified: BOOLEAN;
BEGIN
	i := 0; first := TRUE; qualified := FALSE;
	WHILE (i < LEN(text)) & (text[i] # 0X) DO
		ch := text[i]; INC(i);
		IF (ch = '-') & ~first & ~qualified THEN first := TRUE; qualified := TRUE
		ELSIF ((ch >= 'A') & (ch <= 'Z')) OR ((ch >= 'a') & (ch <= 'z')) OR (ch = '_') OR
			(~first & (ch >= '0') & (ch <= '9')) THEN first := FALSE
		ELSE RETURN FALSE END
	END;
	RETURN (i < LEN(text)) & ~first
END Identifier;

PROCEDURE ReadWord*(at: ADDRESS; VAR text: ARRAY OF CHAR): BOOLEAN;
VAR i: SIGNED64;
BEGIN
	IF at = 0 THEN RETURN FALSE END;
	FOR i := 0 TO LEN(text)-1 DO
		SYSTEM.GET(at+i,text[i]); IF text[i] = 0X THEN RETURN i > 0 END
	END;
	RETURN FALSE
END ReadWord;

PROCEDURE AsModule(CONST name: O.SegmentedName; VAR module: Name): BOOLEAN;
BEGIN
	IF (name[0] < 0) OR (name[1] # -1) THEN RETURN FALSE END;
	StringPool.GetString(name[0],module); RETURN Identifier(module)
END AsModule;

PROCEDURE ObjectPath(CONST directory: Path; CONST module: Name; VAR path: Path): BOOLEAN;
VAR i,n: SIGNED32;
BEGIN
	n := 0;
	WHILE (n < LEN(directory)) & (directory[n] # 0X) DO INC(n) END;
	i := 0; WHILE module[i] # 0X DO INC(i) END;
	IF n+i+5 >= LEN(path) THEN RETURN FALSE END;
	COPY(directory,path);
	IF (n > 0) & (path[n-1] # '/') THEN path[n] := '/'; INC(n) END;
	i := 0;
	WHILE module[i] # 0X DO path[n] := module[i]; INC(n); INC(i) END;
	path[n] := '.'; path[n+1] := 'O'; path[n+2] := 'b'; path[n+3] := 'j'; path[n+4] := 0X;
	RETURN TRUE
END ObjectPath;

PROCEDURE Header(reader: S.Reader; CONST expected: ARRAY OF CHAR): BOOLEAN;
VAR i: SIGNED64;
BEGIN
	FOR i := 0 TO LEN(expected)-1 DO
		IF expected[i] = 0X THEN RETURN TRUE END;
		IF reader.Get() # expected[i] THEN RETURN FALSE END
	END;
	RETURN FALSE
END Header;

(* Preserve A2 Linker.ReadObjectFile's dependency-first initialization order.
   Runtime-generated fixups not listed in requires must be supplied as roots. *)
PROCEDURE Load(linker: Loader; table: L.HashTableSegmentedName; visiting,done: L.Block;
	CONST options: Options; CONST module: Name; depth: SIGNED32);
VAR reader: FS.Reader; offers,requires: O.NameList; key: O.SegmentedName; state: L.Block;
	fd,status,i: SIGNED64; path: Path; imported: Name; stat: F.Status;
BEGIN
	IF (module = 'SYSTEM') OR (module = 'system') THEN RETURN END;
	O.StringToSegmentedName(module,key); state := table.Get(key);
	IF state = done THEN RETURN END;
	IF (state = visiting) OR (depth >= MaxDepth) THEN linker.Error(module,'cyclic or too-deep import graph'); RETURN END;
	table.Put(key,visiting);
	IF ~ObjectPath(options.directory,module,path) THEN linker.Error(module,'object path too long'); RETURN END;
	IF options.searchInstalled THEN fd := Paths.Find(ADDRESS OF path[0],F.ReadOnly+F.CloseOnExec+F.NonBlocking)
	ELSE fd := F.Open(path,F.ReadOnly+F.CloseOnExec+F.NonBlocking,0)
	END;
	IF fd < 0 THEN linker.Error(path,'cannot open object'); RETURN END;
	IF (F.Stat(SIGNED32(fd),stat) # 0) OR ~F.IsRegular(stat) THEN linker.Error(path,'expected regular object file')
	ELSE
		NEW(reader,SIGNED32(fd),0);
		IF reader = NIL THEN linker.Error(path,'cannot allocate reader')
		ELSIF ~Header(reader,'FoxOFB v8.') THEN linker.Error(path,'expected FoxOFB v8')
		ELSE
			reader.SetPos(0); L.OffersRequires(reader,offers,requires);
			IF (offers = NIL) OR (LEN(offers) # 1) OR (offers[0] # key) THEN linker.Error(path,'object does not offer requested module') END;
			i := 0;
			WHILE ~linker.error & (requires # NIL) & (i < LEN(requires)) DO
				IF AsModule(requires[i],imported) THEN Load(linker,table,visiting,done,options,imported,depth+1)
				ELSE linker.Error(path,'invalid import name') END;
				INC(i)
			END;
			IF ~linker.error THEN
				reader.SetPos(0); linker.Expect(key[0]); L.Load(reader,linker);
				IF ~linker.error & ~linker.tagged THEN linker.Error(path,'missing kernel ABI marker') END;
				IF ~linker.error THEN linker.EnterBlocks; table.Put(key,done) END
			END
		END
	END;
	status := F.Close(SIGNED32(fd))
END Load;

PROCEDURE Link*(CONST options: Options; CONST modules: Args.List; messages: Diagnostics.Diagnostics): SIGNED32;
VAR image: Image; linker: Loader; table: L.HashTableSegmentedName;
	visiting,done: L.Block; module: Name; i: SIGNED64;
BEGIN
	NEW(image); NEW(table,32); NEW(visiting); NEW(done);
	IF (image = NIL) OR (messages = NIL) OR (table = NIL) OR (visiting = NIL) OR (done = NIL) THEN RETURN 1 END;
	NEW(linker,messages,NIL,L.UseInitCode,image,image);
	IF linker = NIL THEN RETURN 1 END;
	FOR i := 0 TO modules.count-1 DO
		IF ~ReadWord(Args.Item(modules,i),module) OR ~Identifier(module) THEN
			linker.Error('input','invalid module name'); RETURN 2
		END;
		Load(linker,table,visiting,done,options,module,0);
		IF linker.error THEN RETURN 1 END
	END;
	linker.Link;
	IF linker.error OR ~image.Save(options.output,options.executable,linker) THEN RETURN 1 END;
	RETURN 0
END Link;

END KernelLinker.

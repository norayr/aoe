MODULE KernelSymbolCheck;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, H := KernelObjectHeaders, S := KernelObjectSections, Args := KernelArguments,
	I := KernelRawImages, Imports := KernelImports, Exports := KernelRuntimeExports, Names := KernelCommandNames,
	Paths := KernelObjectPaths, KernelIO, Sys := LinuxAMD64Syscalls;

CONST Separator = 1FX; Slots = I.Slots;
TYPE Entry = RECORD key: SIGNED32; defined: BOOLEAN; offered, needed: SIGNED64; address: ADDRESS END;
	Command = POINTER TO RECORD
		name: Names.Identifier; slot, signature: SIGNED32; entry: I.Entry; next: Command
	END;
	Module = POINTER TO RECORD name: Names.Identifier; index: SIGNED32; commands: Command; next: Module END;
	(* Like Mapping, this handle is caller-owned and must not move or be copied. *)
	ModuleImage* = RECORD map: I.Mapping; commands: Command END;
	Table = OBJECT
	VAR entries: ARRAY Slots OF Entry; strings: ARRAY 65536 OF CHAR; used: SIGNED32;
		strict, tagged, command: BOOLEAN;
		pluginSlot, signature: SIGNED32; init: I.Initializer; target: Names.Target;
		commands: Command; modules, current: Module;
		runImage: I.Image; (* only Run may bind resident symbols *)
		(* Segment separators cannot collide with bytes in a segment: JoinName
		   rejects control characters. Keep a literal '.' in a segment intact. *)
		PROCEDURE Find(CONST key: ARRAY OF CHAR; create: BOOLEAN): SIGNED32;
		VAR n, i, slot, probes: SIGNED32;
		BEGIN
			n := 0; slot := 0;
			WHILE key[n] # 0X DO slot := (slot*31+ORD(key[n])) MOD Slots; INC(n) END;
			FOR probes := 1 TO Slots DO
				IF entries[slot].key = 0 THEN
					IF ~create OR (n+1 > LEN(strings)-used) THEN RETURN -1 END;
					entries[slot].key := used+1;
					FOR i := 0 TO n DO strings[used+i] := key[i] END;
					INC(used,n+1); RETURN slot
				END;
				i := 0;
				WHILE key[i] = strings[entries[slot].key-1+i] DO
					IF key[i] = 0X THEN RETURN slot END; INC(i)
				END;
				slot := (slot+1) MOD Slots
			END;
			RETURN -1
		END Find;

		PROCEDURE Error(slot: SIGNED32; CONST message: ARRAY OF CHAR);
		VAR i, pos: SIGNED32; text: ARRAY 1024 OF CHAR; ignored: SIGNED64;
		BEGIN
			pos := entries[slot].key-1; i := 0;
			WHILE strings[pos+i] # 0X DO
				IF strings[pos+i] = Separator THEN text[i] := '.' ELSE text[i] := strings[pos+i] END; INC(i)
			END;
			text[i] := 0X; ignored := KernelIO.WriteAll(2,message,LEN(message)-1); KernelIO.ErrorLine(text);
		END Error;

		PROCEDURE Symbol(kind: SIGNED32; CONST h: H.Header; CONST name: H.Name; fp: SIGNED64): SIGNED32;
		VAR key: ARRAY 1024 OF CHAR; slot: SIGNED32; address: ADDRESS; offered: SIGNED64; implicit: BOOLEAN;
		BEGIN
			IF strict & ~S.CheckMarker(kind,h,name,tagged) THEN
				KernelIO.ErrorLine("incompatible kernel ABI marker"); RETURN -1
			END;
			IF ~H.JoinName(h,name,Separator,key) THEN RETURN -1 END;
			slot := Find(key,TRUE);
			IF slot < 0 THEN KernelIO.ErrorLine("symbol table limit exceeded"); RETURN -1 END;
			IF (runImage # NIL) & Exports.Resident(h,name[0]) THEN
				IF kind # S.Reference THEN Error(slot,"cannot redefine resident symbol: "); RETURN -1 END;
				address := Exports.Lookup(h,name,offered,implicit);
				IF address = 0 THEN Error(slot,"unknown runtime export: "); RETURN -1 END;
				IF (fp # offered) & ~((fp = 0) & implicit) THEN Error(slot,"runtime fingerprint mismatch: "); RETURN -1 END;
				entries[slot].defined := TRUE; entries[slot].offered := offered;
				runImage.Resident(slot,address); RETURN slot
			END;
			IF (kind = S.Section) & (h.offers.count = 1) & (name[0] = h.offers.entry[0][0]) & (name[1] >= 0) & (name[2] = -1) THEN
				IF H.SegmentIs(h,name[1],"@Body") THEN init.body := slot
				ELSIF H.SegmentIs(h,name[1],"@BodyStub") THEN init.stub := slot END
			END;
			IF (current # NIL) & (kind # S.Reference) & (name[0] # h.offers.entry[0][0]) THEN
				Error(slot,'definition outside offered module: '); RETURN -1
			END;
			IF (runImage # NIL) & (kind = S.CodeAlias) & (name[1] >= 0) & (name[2] = -1) &
				(h.offers.count = 1) & (h.offers.entry[0][0] = name[0]) &
				((current # NIL) OR H.SegmentIs(h,name[0],target.module)) THEN
				IF ~RememberCommand(h,name,fp,slot) THEN RETURN -1 END
			END;
			IF kind = S.Reference THEN
				IF fp # 0 THEN
					IF (entries[slot].needed # 0) & (entries[slot].needed # fp) THEN Error(slot,"conflicting references: "); RETURN -1 END;
					entries[slot].needed := fp
				END
			ELSE
				IF entries[slot].defined THEN Error(slot,"duplicate definition: "); RETURN -1 END;
				entries[slot].defined := TRUE; entries[slot].offered := fp
			END;
			RETURN slot
		END Symbol;

		PROCEDURE RememberCommand(CONST h: H.Header; CONST name: H.Name; fp: SIGNED64; slot: SIGNED32): BOOLEAN;
		VAR text: ARRAY 256 OF CHAR; candidate: Names.Target; kind: SIGNED32; command: Command; root: BOOLEAN;
		BEGIN
			root := H.SegmentIs(h,name[0],target.module);
			IF root & (target.proc[0] # 0X) & H.SegmentIs(h,name[1],target.proc) THEN
				kind := Names.Match(target,fp,S.ContextCommands);
				IF kind # Names.NoEntry THEN pluginSlot := slot; signature := kind END
			END;
			IF ((current # NIL) OR (target.proc[0] = 0X)) & H.Format(h,name,text) & Names.Parse(ADDRESS OF text[0],candidate) THEN
				kind := Names.Match(candidate,fp,S.ContextCommands);
				IF kind # Names.NoEntry THEN
					NEW(command); IF command = NIL THEN KernelIO.ErrorLine('cannot allocate command entry'); RETURN FALSE END;
					command.name := candidate.proc; command.slot := slot; command.signature := kind;
					IF current # NIL THEN command.next := current.commands; current.commands := command
					ELSE command.next := commands; commands := command END;
					IF root & (target.proc[0] = 0X) THEN pluginSlot := slot; signature := kind END
				END
			END;
			RETURN TRUE
		END RememberCommand;

		PROCEDURE Complete(): BOOLEAN;
		VAR i: SIGNED32;
		BEGIN
			FOR i := 0 TO Slots-1 DO
				IF entries[i].key # 0 THEN
					IF ~entries[i].defined THEN Error(i,"unresolved: "); RETURN FALSE END;
					IF (entries[i].needed # 0) & (entries[i].needed # entries[i].offered) THEN Error(i,"fingerprint mismatch: "); RETURN FALSE END
				END
			END;
			RETURN TRUE
		END Complete;

		PROCEDURE Lookup(CONST key: ARRAY OF CHAR; VAR fingerprint: SIGNED64): ADDRESS;
		VAR i: SIGNED32;
		BEGIN
			i := Find(key,FALSE);
			IF i < 0 THEN RETURN 0 END;
			fingerprint := entries[i].offered; RETURN entries[i].address
		END Lookup;

		PROCEDURE Publish;
		VAR i: SIGNED32;
		BEGIN
			FOR i := 0 TO Slots-1 DO
				IF entries[i].defined THEN entries[i].address := runImage.LocalAddress(i) END
			END;
			runImage := NIL; current := NIL
		END Publish;
	END Table;
	Group = POINTER TO RECORD map: I.Mapping; symbols: Table; graph: Imports.Queue; next: Group END;
	(* Whole-session ownership: newer mappings may point into earlier ones.
	   Keep every mapping until reverse-order teardown. Calls are serialized. *)
	Session* = RECORD head: Group; count: SIGNED32; busy: BOOLEAN END;
	VisitName* = PROCEDURE {DELEGATE}(CONST name: ARRAY OF CHAR): BOOLEAN;

PROCEDURE Existing(group: Group; CONST name: ARRAY OF CHAR; VAR module: Module): Group;
BEGIN
	WHILE group # NIL DO
		module := group.symbols.modules;
		WHILE module # NIL DO
			IF Args.Matches(ADDRESS OF module.name[0],name) THEN RETURN group END;
			module := module.next
		END;
		group := group.next
	END;
	module := NIL; RETURN NIL
END Existing;

PROCEDURE Select(image: I.Image; CONST loaded: I.Mapping; command: Command): BOOLEAN;
BEGIN
	WHILE command # NIL DO
		IF ~image.Select(loaded,command.slot,command.signature,command.entry) THEN RETURN FALSE END;
		command := command.next
	END;
	RETURN TRUE
END Select;

PROCEDURE Process(CONST args: Args.List; image: I.Image; bind: BOOLEAN; CONST target: Names.Target;
	VAR loaded: I.Mapping; VAR operands: Args.List; VAR commands: Command; group: Group): SIGNED64;
VAR table: Table; r: H.Reader; h: H.Header; first, i, files, fd, closed, result: SIGNED64;
	ok, strict, discover: BOOLEAN; q: Imports.Queue; path: ADDRESS; module: Module;
	index, expected, n: SIGNED32; order: Imports.Order;
	initializers, sorted: ARRAY Imports.MaxModules OF I.Initializer;
	reused: ARRAY Imports.MaxModules OF Group;
	fresh: ARRAY Imports.MaxModules OF Module;

	PROCEDURE Reuse(CONST key: ARRAY OF CHAR; VAR fingerprint: SIGNED64): ADDRESS;
	VAR k,j: SIGNED32;
	BEGIN
		FOR k := 1 TO q.count-1 DO
			IF reused[k] # NIL THEN
				j := 0;
				WHILE (q.names[k][j] # 0X) & (q.names[k][j] = key[j]) DO INC(j) END;
				IF (q.names[k][j] = 0X) & (key[j] = Separator) THEN RETURN reused[k].symbols.Lookup(key,fingerprint) END
			END
		END;
		RETURN 0
	END Reuse;

	PROCEDURE ResolveImports;
	VAR k,j,start: SIGNED32; key: ARRAY 1024 OF CHAR; address: ADDRESS; fingerprint: SIGNED64;
	BEGIN
		FOR k := 0 TO Slots-1 DO
			IF (table.entries[k].key # 0) & ~table.entries[k].defined THEN
				start := table.entries[k].key-1; j := 0;
				WHILE table.strings[start+j] # 0X DO key[j] := table.strings[start+j]; INC(j) END;
				key[j] := 0X; address := Reuse(key,fingerprint);
				IF address # 0 THEN
					table.entries[k].defined := TRUE; table.entries[k].offered := fingerprint; image.Resident(k,address)
				END
			END
		END
	END ResolveImports;

	PROCEDURE ReadObject(): SIGNED64;
	BEGIN
		IF discover THEN path := Imports.Path(q,SIGNED32(i)) ELSE path := Args.Item(args,i) END;
		IF path = 0 THEN KernelIO.ErrorLine("object path too long"); RETURN 1 END;
		IF target.module[0] # 0X THEN fd := Paths.Find(path,0) ELSE fd := Paths.Open(path,0) END;
		IF fd < 0 THEN
			IF (target.module[0] # 0X) & (i = 0) & (fd = -2) THEN
				KernelIO.ErrorLine("kernelcli: unknown command; cannot find:"); KernelIO.ErrorLine(table.target.path); RETURN 2
			END;
			IF discover THEN Imports.Missing(q,SIGNED32(i)) ELSE KernelIO.ErrorLine("cannot open object file") END;
			RETURN 1
		END;
		table.tagged := FALSE; table.init.body := -1; table.init.stub := -1;
		H.Open(r,SIGNED32(fd)); ok := H.Read(r,h);
		IF ok & (target.module[0] # 0X) & (i = 0) THEN
			ok := H.Offers(h,table.target.module);
			IF ~ok THEN KernelIO.ErrorLine("command object does not offer requested module") END
		END;
		IF ok & bind THEN
			expected := -1; IF discover THEN expected := SIGNED32(i) END;
			ok := Imports.Record(q,expected,h,index); IF discover THEN files := q.count END
		END;
		IF ok & (group # NIL) THEN
			NEW(module); ok := module # NIL;
			IF ok THEN
				COPY(q.names[index],module.name); module.index := index;
				fresh[index] := module; table.current := module
			END
		END;
		ok := ok & S.Read(r,h,table.Symbol,image);
		closed := Sys.Call3(3,fd,0,0);
		IF ~ok OR (closed # 0) THEN KernelIO.ErrorLine("object check failed"); RETURN 1 END;
		IF table.strict & ~table.tagged THEN KernelIO.ErrorLine("missing kernel ABI marker"); RETURN 1 END;
		IF bind THEN initializers[index] := table.init END;
		RETURN 0
	END ReadObject;

BEGIN
	strict := Args.Matches(Args.Item(args,0),"--kernel-abi");
	IF strict & (image = NIL) THEN first := 1 ELSE first := 0 END;
	NEW(table); IF table = NIL THEN KernelIO.ErrorLine("cannot allocate symbol table"); RETURN 1 END;
	table.strict := strict OR (image # NIL);
	table.pluginSlot := -1;
	files := args.count; operands := args;
	IF target.module[0] # 0X THEN
		table.target := target; files := 1; table.command := TRUE
	ELSIF bind THEN
		(* Only the prefix before the first -- is a list of object files. *)
		WHILE (operands.count > 0) & ~Args.Matches(Args.Item(operands,0),"--") DO Args.SkipFirst(operands) END;
		files := args.count-operands.count; table.command := operands.count > 0;
		IF table.command THEN Args.SkipFirst(operands) END;
		Names.Plugin(table.command,table.target)
	END;
	IF files = first THEN KernelIO.ErrorLine("expected one or more object filenames"); RETURN 2 END;
	discover := bind & (files = 1);
	IF bind THEN
		table.runImage := image;
		path := 0;
		IF target.module[0] # 0X THEN path := ADDRESS OF table.target.path[0] ELSIF discover THEN path := Args.Item(args,0) END;
		IF ~Imports.Init(q,path) THEN RETURN 1 END
	END;
	i := first;
	WHILE i < files DO
		IF (group # NIL) & (i > 0) THEN reused[i] := Existing(group.next,q.names[i],module) END;
		IF (group # NIL) & (reused[i] # NIL) THEN
			IF ~Imports.Reuse(q,SIGNED32(i),reused[i].graph,module.index) THEN RETURN 1 END;
			files := q.count; initializers[i].body := -1; initializers[i].stub := -1
		ELSE
			result := ReadObject(); IF result # 0 THEN RETURN result END
		END;
		INC(i)
	END;
	IF group # NIL THEN ResolveImports END;
	IF ~table.Complete() THEN RETURN 1 END;
	IF bind THEN
		IF (table.pluginSlot < 0) & ~((group # NIL) & (target.proc[0] = 0X)) THEN
			IF (target.module[0] # 0X) & (target.proc[0] = 0X) THEN KernelIO.ErrorLine('module has no supported commands')
			ELSIF target.module[0] # 0X THEN
				IF S.ContextCommands THEN KernelIO.ErrorLine("expected an exported command: no parameters, Commands.Context, or KernelArguments.List")
				ELSE KernelIO.ErrorLine("expected exported command without parameters or with (CONST args: KernelArguments.List): SIGNED32")
				END
			ELSIF table.command THEN KernelIO.ErrorLine("expected exported KernelPlugin.Command(CONST args: KernelArguments.List): SIGNED32")
			ELSE KernelIO.ErrorLine("expected exported KernelPlugin.Run(): SIGNED32") END;
			RETURN 1
		END;
		IF ~Imports.InitOrder(q,order) THEN RETURN 1 END;
		FOR n := 0 TO q.count-1 DO sorted[n] := initializers[order[n]] END;
		IF group # NIL THEN
			(* Preserve initialization order for inspection, omitting reused nodes. *)
			FOR n := q.count-1 TO 0 BY -1 DO
				module := fresh[order[n]];
				IF module # NIL THEN module.next := table.modules; table.modules := module END
			END
		END;
		IF ~image.Map(table.pluginSlot,sorted,q.count,table.signature,loaded) THEN KernelIO.ErrorLine("cannot load synchronous kernel plugin image"); RETURN 1 END;
		ok := Select(image,loaded,table.commands);
		module := table.modules;
		WHILE ok & (module # NIL) DO ok := Select(image,loaded,module.commands); module := module.next END;
		IF ~ok THEN ok := I.Close(loaded); KernelIO.ErrorLine('cannot bind command entry'); RETURN 1 END;
		IF group # NIL THEN table.Publish; group.symbols := table; group.graph := q END;
		commands := table.commands;
		RETURN 0
	END;
	IF (image # NIL) & ~image.Write() THEN KernelIO.ErrorLine("relocation out of range or image write failed"); RETURN 1 END;
	RETURN 0
END Process;

PROCEDURE Files(CONST args: Args.List; image: I.Image): SIGNED64;
VAR target: Names.Target; loaded: I.Mapping; operands: Args.List; unused: Command;
BEGIN target.module[0] := 0X; RETURN Process(args,image,FALSE,target,loaded,operands,unused,NIL) END Files;

PROCEDURE Check*(CONST args: Args.List): SIGNED64;
BEGIN RETURN Files(args,NIL) END Check;

PROCEDURE Relocate*(CONST args: Args.List): SIGNED64;
VAR image: I.Image;
BEGIN NEW(image); IF image = NIL THEN RETURN 1 END; RETURN Files(args,image) END Relocate;

PROCEDURE RunOnce(VAR loaded: I.Mapping; CONST operands: Args.List): SIGNED64;
VAR status: SIGNED32; ran: BOOLEAN;
BEGIN
	ran := I.Invoke(loaded,operands,status);
	IF ~I.Close(loaded) OR ~ran THEN KernelIO.ErrorLine("cannot load synchronous kernel plugin image"); RETURN 1 END;
	RETURN status
END RunOnce;

PROCEDURE Run*(CONST args: Args.List): SIGNED64;
VAR image: I.Image; target: Names.Target; loaded: I.Mapping; operands: Args.List; result: SIGNED64; unused: Command;
BEGIN
	NEW(image); IF image = NIL THEN RETURN 1 END;
	target.module[0] := 0X; result := Process(args,image,TRUE,target,loaded,operands,unused,NIL);
	IF result # 0 THEN RETURN result END;
	RETURN RunOnce(loaded,operands)
END Run;

(* Bind one named command and its dependency closure without running code. *)
PROCEDURE Bind(CONST name: Names.Target; VAR loaded: I.Mapping; VAR commands: Command; group: Group): SIGNED64;
VAR image: I.Image; args,unused: Args.List;
BEGIN
	IF name.module[0] = 0X THEN RETURN 2 END;
	NEW(image); IF image = NIL THEN RETURN 1 END;
	Args.Slice(-1,args); RETURN Process(args,image,TRUE,name,loaded,unused,commands,group)
END Bind;

(* Select all supported command aliases from the requested module, not
   its imports, while reading the same checked bytes as the relocator. *)
PROCEDURE BindModule*(CONST name: Names.Target; VAR loaded: ModuleImage): SIGNED64;
BEGIN
	IF (name.proc[0] # 0X) OR (loaded.commands # NIL) THEN RETURN 2 END;
	RETURN Bind(name,loaded.map,loaded.commands,NIL)
END BindModule;

PROCEDURE FindCommand(command: Command; CONST name: Names.Identifier): Command;
BEGIN
	WHILE (command # NIL) & ~Args.Matches(ADDRESS OF command.name[0],name) DO command := command.next END;
	RETURN command
END FindCommand;

PROCEDURE Invoke*(VAR loaded: ModuleImage; CONST name: Names.Identifier; CONST operands: Args.List;
	VAR status: SIGNED32): BOOLEAN;
VAR command: Command;
BEGIN
	command := FindCommand(loaded.commands,name);
	RETURN (command # NIL) & I.InvokeAt(loaded.map,command.entry,operands,status)
END Invoke;

PROCEDURE Close*(VAR loaded: ModuleImage): BOOLEAN;
BEGIN
	IF ~I.Close(loaded.map) THEN RETURN FALSE END;
	loaded.commands := NIL; RETURN TRUE
END Close;

PROCEDURE BindGroup(CONST session: Session; CONST name: Names.Target; VAR group: Group): SIGNED64;
VAR unused: Command;
BEGIN
	IF session.count = I.MaxImages THEN KernelIO.ErrorLine('session image limit exceeded'); RETURN 1 END;
	NEW(group); IF group = NIL THEN RETURN 1 END;
	group.next := session.head;
	RETURN Bind(name,group.map,unused,group)
END BindGroup;

PROCEDURE CodeRanges(CONST session: Session; except: Group; VAR code: ARRAY OF I.CodeRange): SIGNED32;
VAR other: Group; n: SIGNED32;
BEGIN
	n := 0; other := session.head;
	WHILE other # NIL DO
		IF other # except THEN
			ASSERT(n < LEN(code));
			IF I.Code(other.map,code[n]) THEN INC(n) END
		END;
		other := other.next
	END;
	RETURN n
END CodeRanges;

PROCEDURE SessionCommand(VAR session: Session; CONST name: Names.Target; CONST operands: Args.List): SIGNED64;
VAR group,other: Group; module: Module; command: Command; fresh,ran,ignored: BOOLEAN;
	status,n: SIGNED32; result: SIGNED64; code: ARRAY I.MaxImages-1 OF I.CodeRange;
BEGIN
	IF (name.module[0] = 0X) OR (name.proc[0] = 0X) THEN RETURN 2 END;
	group := Existing(session.head,name.module,module); fresh := group = NIL;
	IF fresh THEN
		result := BindGroup(session,name,group); IF result # 0 THEN RETURN result END;
		(* Bind validated the requested entry. Do not publish the group before
		   the first call reaches its bodies (context setup can still fail). *)
		other := Existing(group,name.module,module);
		IF other # group THEN HALT(106) END
	END;
	command := FindCommand(module.commands,name.proc);
	IF command = NIL THEN
		IF fresh THEN ignored := I.Close(group.map) END;
		KernelIO.ErrorLine('expected an exported command in session module'); RETURN 1
	END;
	n := CodeRanges(session,group,code);
	ran := I.InvokeIn(group.map,command.entry,operands,code,n,status);
	IF fresh THEN
		IF ran THEN session.head := group; INC(session.count)
		ELSE ignored := I.Close(group.map) END
	END;
	IF ~ran THEN KernelIO.ErrorLine('cannot invoke session command'); RETURN 1 END;
	RETURN status
END SessionCommand;

PROCEDURE DispatchSession*(VAR session: Session; CONST name: Names.Target; CONST operands: Args.List): SIGNED64;
VAR status: SIGNED64;
BEGIN
	IF session.busy THEN RETURN 1 END;
	session.busy := TRUE; status := SessionCommand(session,name,operands); session.busy := FALSE;
	RETURN status
END DispatchSession;

PROCEDURE LoadSession*(VAR session: Session; CONST name: Names.Target; VAR already: BOOLEAN): SIGNED64;
VAR group: Group; module: Module; result: SIGNED64; n: SIGNED32; ignored: BOOLEAN;
	code: ARRAY I.MaxImages-1 OF I.CodeRange;
BEGIN
	already := FALSE;
	IF session.busy OR (name.module[0] = 0X) OR (name.proc[0] # 0X) THEN RETURN 1 END;
	already := Existing(session.head,name.module,module) # NIL;
	IF already THEN RETURN 0 END;
	session.busy := TRUE;
	result := BindGroup(session,name,group);
	IF result = 0 THEN
		n := CodeRanges(session,group,code);
		IF I.Initialize(group.map,code,n) THEN session.head := group; INC(session.count)
		ELSE ignored := I.Close(group.map); KernelIO.ErrorLine('cannot initialize session module'); result := 1
		END
	END;
	session.busy := FALSE; RETURN result
END LoadSession;

PROCEDURE CloseSession*(VAR session: Session): BOOLEAN;
VAR ok: BOOLEAN;
BEGIN
	IF session.busy THEN RETURN FALSE END;
	ok := TRUE;
	WHILE session.head # NIL DO
		IF ~I.Close(session.head.map) THEN ok := FALSE END;
		session.head := session.head.next
	END;
	session.count := 0; RETURN ok
END CloseSession;

PROCEDURE IsLoaded*(CONST session: Session; CONST name: ARRAY OF CHAR): BOOLEAN;
VAR module: Module;
BEGIN RETURN Existing(session.head,name,module) # NIL END IsLoaded;

(* Observe only published groups; neither this nor VisitCommands reads disk. *)
PROCEDURE VisitModules*(CONST session: Session; reverse: BOOLEAN; visit: VisitName): BOOLEAN;
	PROCEDURE Modules(module: Module): BOOLEAN;
	BEGIN
		IF module = NIL THEN RETURN TRUE END;
		IF reverse THEN RETURN Modules(module.next) & visit(module.name) END;
		RETURN visit(module.name) & Modules(module.next)
	END Modules;

	PROCEDURE Groups(group: Group): BOOLEAN;
	BEGIN
		IF group = NIL THEN RETURN TRUE END;
		IF reverse THEN RETURN Modules(group.symbols.modules) & Groups(group.next) END;
		RETURN Groups(group.next) & Modules(group.symbols.modules)
	END Groups;
BEGIN RETURN Groups(session.head) END VisitModules;

PROCEDURE VisitCommands*(CONST session: Session; CONST name: ARRAY OF CHAR; visit: VisitName): BOOLEAN;
VAR module: Module; command: Command;
BEGIN
	IF Existing(session.head,name,module) = NIL THEN RETURN FALSE END;
	command := module.commands;
	WHILE command # NIL DO
		IF ~visit(command.name) THEN RETURN FALSE END;
		command := command.next
	END;
	RETURN TRUE
END VisitCommands;

PROCEDURE Dispatch*(CONST name: Names.Target; CONST operands: Args.List): SIGNED64;
VAR loaded: I.Mapping; result: SIGNED64; unused: Command;
BEGIN
	IF name.proc[0] = 0X THEN RETURN 2 END;
	result := Bind(name,loaded,unused,NIL); IF result # 0 THEN RETURN result END;
	RETURN RunOnce(loaded,operands)
END Dispatch;

END KernelSymbolCheck.

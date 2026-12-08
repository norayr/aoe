MODULE KernelRuntimeExports;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, H := KernelObjectHeaders, Args := KernelArguments, Builtins, Heaps, KernelCollector, KernelIO
	#IF KERNEL_WIDE_SHELL THEN
	, KernelInstances, KernelLoadedWorkers, KernelMonitors, KernelThreads, KernelGrepFiles
	#END
	;

(* The v1/v2 resident interface. Keep the procedure type beside its
   Fox fingerprint so the static build also checks the implementation. *)
CONST WriteLineFP = 08967640985FA2F25H; WriteAllFP = 0D6B040322D163295H; ItemFP = 06885E0B24F425AD0H;
	CurrentItemFP = 0CB67E277D7F2701BH;
	CompareStringFP = 0A248B7688725C962H; CopyStringFP = 0386CAA60EF3980EBH;
	(* Fingerprints of kernel/amd64/Heaps.Mod, not the hosted SIZE signatures. *)
	NewSysFP = 0F8716D2BFF62F243H; NewArrayFP = 082C2746F05512FF1H;
	NewRecFP = 0F8716D2BFF61D54BH;
	CopyRecordFP = 0F7F10B89699DC9FEH; CopyArrayFP = 0759F960195A2C8EBH;
	EnableCollectorFP = 0B232954A189BA197H; CollectFP = 018509D442350834AH;
	#IF KERNEL_WIDE_SHELL THEN
	NewObjectFP = 02162737F382220BBH;
	ActivateFP = 09AE914D2461B8343H; EnterFP = 056F8B1CEA553A205H;
	LeaveFP = 0DDD2FD76A553A201H; WaitUntilFP = 0D3738B252560B0FCH;
	ModuleEnterFP = 06FD2E0484A821F51H; ModuleLeaveFP = 0E4F8ACF04A821F55H;
	ModuleWaitUntilFP = 07453E584AC1CFE94H;
	GrepScanFP = 0CB5EEC5EE077F9D8H;
	#END
TYPE LineWriter = PROCEDURE(fd: SIGNED32; CONST message: ARRAY OF CHAR): SIGNED64;
	Writer = PROCEDURE(fd: SIGNED32; CONST buffer: ARRAY OF CHAR; count: SIGNED64): SIGNED64;
	ItemReader = PROCEDURE(CONST args: Args.List; index: SIGNED64): ADDRESS;
	CurrentReader = PROCEDURE(index: SIGNED64): ADDRESS;
	StringCompare = PROCEDURE(CONST left,right: ARRAY OF CHAR): SIGNED8;
	StringCopy = PROCEDURE(VAR dest: ARRAY OF CHAR; CONST src: ARRAY OF CHAR);
	SystemAlloc = PROCEDURE(VAR p: ANY; bytes: SIGNED64; realtime: BOOLEAN);
	RecordAlloc = PROCEDURE(VAR p: ANY; tag: ADDRESS; realtime: BOOLEAN);
	ArrayAlloc = PROCEDURE(CONST dimensions: ARRAY OF SIGNED64; tag: ADDRESS; staticElements,elementSize: SIGNED64; VAR dest: ANY);
	RecordCopy = PROCEDURE(src,dest,tag: ADDRESS);
	ArrayCopy = PROCEDURE(src,dest,tag: ADDRESS; elements: SIGNED64);
	CollectorOp = PROCEDURE(): SIGNED64;

PROCEDURE Resident*(CONST h: H.Header; module: SIGNED32): BOOLEAN;
BEGIN
	#IF KERNEL_WIDE_SHELL THEN
	IF H.SegmentIs(h,module,"KernelInstances") OR H.SegmentIs(h,module,"KernelMonitors") OR H.SegmentIs(h,module,"Commands") OR
		H.SegmentIs(h,module,"Streams") OR H.SegmentIs(h,module,"KernelGrepFiles") THEN RETURN TRUE END;
	#END
	RETURN H.SegmentIs(h,module,"KernelIO") OR H.SegmentIs(h,module,"KernelArguments") OR
		H.SegmentIs(h,module,"Builtins") OR H.SegmentIs(h,module,"Heaps") OR H.SegmentIs(h,module,"KernelCollector")
END Resident;

(* Called only for names whose first segment identifies a resident module. *)
PROCEDURE Lookup*(CONST h: H.Header; CONST name: H.Name; VAR fingerprint: SIGNED64; VAR implicit: BOOLEAN): ADDRESS;
VAR line: LineWriter; write: Writer; item: ItemReader; current: CurrentReader;
	compare: StringCompare; copy: StringCopy; alloc: SystemAlloc; arrayAlloc: ArrayAlloc; recordAlloc: RecordAlloc;
	gc: CollectorOp; copyRecord: RecordCopy; copyArray: ArrayCopy;
	#IF KERNEL_WIDE_SHELL THEN
	newObject: PROCEDURE(VAR obj: ADDRESS; tag: ADDRESS);
	activate: PROCEDURE(body: KernelThreads.Body; self: ADDRESS);
	monitor: PROCEDURE(self: ADDRESS);
	waitUntil: PROCEDURE(self: ADDRESS; predicate: KernelMonitors.Predicate; frame: ADDRESS);
	moduleMonitor: PROCEDURE(VAR monitor: KernelMonitors.Monitor);
	moduleWaitUntil: PROCEDURE(VAR monitor: KernelMonitors.Monitor; predicate: KernelMonitors.Predicate; frame: ADDRESS);
	grepScan: PROCEDURE(CONST mask: ARRAY OF CHAR; matches: KernelGrepFiles.Match; visit: KernelGrepFiles.Visit; error: KernelGrepFiles.Report);
	#END
BEGIN
	implicit := FALSE;
	IF (name[1] < 0) OR (name[2] # -1) THEN RETURN 0 END;
	#IF KERNEL_WIDE_SHELL THEN
	IF H.SegmentIs(h,name[0],"KernelInstances") THEN
		(* These compiler-generated calls can be name-only fixups when
		   KernelInstances is not a source import. Do not bind Join: the
		   loader, not the plugin, owns the worker descriptors. *)
		implicit := TRUE;
		IF H.SegmentIs(h,name[1],"NewObject") THEN
			newObject := KernelInstances.NewObject; fingerprint := NewObjectFP; RETURN SYSTEM.VAL(ADDRESS,newObject)
		ELSIF H.SegmentIs(h,name[1],"Activate") THEN
			activate := KernelLoadedWorkers.Activate; fingerprint := ActivateFP; RETURN SYSTEM.VAL(ADDRESS,activate)
		ELSIF H.SegmentIs(h,name[1],"Enter") THEN
			monitor := KernelInstances.Enter; fingerprint := EnterFP; RETURN SYSTEM.VAL(ADDRESS,monitor)
		ELSIF H.SegmentIs(h,name[1],"Leave") THEN
			monitor := KernelInstances.Leave; fingerprint := LeaveFP; RETURN SYSTEM.VAL(ADDRESS,monitor)
		ELSIF H.SegmentIs(h,name[1],"WaitUntil") THEN
			waitUntil := KernelInstances.WaitUntil; fingerprint := WaitUntilFP; RETURN SYSTEM.VAL(ADDRESS,waitUntil)
		END;
		RETURN 0
	END;
	IF H.SegmentIs(h,name[0],"KernelMonitors") THEN
		(* Fox supplies a writable, zeroed monitor in the image. Unlike
		   the implicit object hooks, these calls always have fingerprints. *)
		IF H.SegmentIs(h,name[1],"Enter") THEN
			moduleMonitor := KernelMonitors.Enter; fingerprint := ModuleEnterFP; RETURN SYSTEM.VAL(ADDRESS,moduleMonitor)
		ELSIF H.SegmentIs(h,name[1],"Leave") THEN
			moduleMonitor := KernelMonitors.Leave; fingerprint := ModuleLeaveFP; RETURN SYSTEM.VAL(ADDRESS,moduleMonitor)
		ELSIF H.SegmentIs(h,name[1],"WaitUntil") THEN
			moduleWaitUntil := KernelMonitors.WaitUntil; fingerprint := ModuleWaitUntilFP;
			RETURN SYSTEM.VAL(ADDRESS,moduleWaitUntil)
		END;
		RETURN 0
	END;
	IF H.SegmentIs(h,name[0],"KernelGrepFiles") & H.SegmentIs(h,name[1],"Scan") THEN
		grepScan := KernelGrepFiles.Scan; fingerprint := GrepScanFP; RETURN SYSTEM.VAL(ADDRESS,grepScan)
	END;
	#END
	IF H.SegmentIs(h,name[0],"KernelIO") THEN
		IF H.SegmentIs(h,name[1],"WriteLine") THEN
			line := KernelIO.WriteLine; fingerprint := WriteLineFP; RETURN SYSTEM.VAL(ADDRESS,line)
		ELSIF H.SegmentIs(h,name[1],"WriteAll") THEN
			write := KernelIO.WriteAll; fingerprint := WriteAllFP; RETURN SYSTEM.VAL(ADDRESS,write)
		END
	ELSIF H.SegmentIs(h,name[0],"Builtins") THEN
		IF H.SegmentIs(h,name[1],"CompareString") THEN
			compare := Builtins.CompareString; fingerprint := CompareStringFP; RETURN SYSTEM.VAL(ADDRESS,compare)
		ELSIF H.SegmentIs(h,name[1],"CopyString") THEN
			copy := Builtins.CopyString; fingerprint := CopyStringFP; RETURN SYSTEM.VAL(ADDRESS,copy)
		END
	ELSIF H.SegmentIs(h,name[0],"Heaps") THEN
		IF H.SegmentIs(h,name[1],"NewSys") THEN
			alloc := Heaps.NewSys; fingerprint := NewSysFP; RETURN SYSTEM.VAL(ADDRESS,alloc)
		ELSIF H.SegmentIs(h,name[1],"NewArray") THEN
			arrayAlloc := Heaps.NewArray; fingerprint := NewArrayFP; RETURN SYSTEM.VAL(ADDRESS,arrayAlloc)
		ELSIF H.SegmentIs(h,name[1],"NewRec") THEN
			recordAlloc := Heaps.NewRec; fingerprint := NewRecFP; RETURN SYSTEM.VAL(ADDRESS,recordAlloc)
		ELSIF H.SegmentIs(h,name[1],"CopyRecord") THEN
			copyRecord := Heaps.CopyRecord; fingerprint := CopyRecordFP; RETURN SYSTEM.VAL(ADDRESS,copyRecord)
		ELSIF H.SegmentIs(h,name[1],"CopyArray") THEN
			copyArray := Heaps.CopyArray; fingerprint := CopyArrayFP; RETURN SYSTEM.VAL(ADDRESS,copyArray)
		END
	ELSIF H.SegmentIs(h,name[0],"KernelCollector") THEN
		IF H.SegmentIs(h,name[1],"Enable") THEN
			gc := KernelCollector.Enable; fingerprint := EnableCollectorFP; RETURN SYSTEM.VAL(ADDRESS,gc)
		ELSIF H.SegmentIs(h,name[1],"Collect") THEN
			gc := KernelCollector.Collect; fingerprint := CollectFP; RETURN SYSTEM.VAL(ADDRESS,gc)
		END
	ELSIF H.SegmentIs(h,name[0],"KernelArguments") THEN
		IF H.SegmentIs(h,name[1],"Item") THEN
			item := Args.Item; fingerprint := ItemFP; RETURN SYSTEM.VAL(ADDRESS,item)
		ELSIF H.SegmentIs(h,name[1],"CurrentItem") THEN
			current := Args.CurrentItem; fingerprint := CurrentItemFP; RETURN SYSTEM.VAL(ADDRESS,current)
		END
	END;
	RETURN 0
END Lookup;

END KernelRuntimeExports.

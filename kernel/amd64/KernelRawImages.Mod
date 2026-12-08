MODULE KernelRawImages;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, Names := KernelCommandNames, Roots := KernelImageRoots, KernelIO, Sys := LinuxAMD64Syscalls
	#IF KERNEL_WIDE_SHELL THEN
	, Commands, KernelContextCall, KernelLoadedWorkers
	#END
	;

(* Non-executable staging storage shared by the raw writer and plugin loader.
   Deferred patches allow forward references without reopening any input. *)
CONST Base* = 08048000H; Slots* = 2048; MaxBytes = 262144; Page = 4096;
TYPE Initializer* = RECORD body*, stub*: SIGNED32 END; (* symbol slots, -1 if absent *)
	Patch = RECORD slot, section, at, width: SIGNED32; relative: BOOLEAN; addend: SIGNED64 END;
	Block = RECORD kind, group, align, start, size, target: SIGNED32; initializer: BOOLEAN END;
	Location = RECORD section, offset: SIGNED32; resident: ADDRESS END;
	Image* = OBJECT
	VAR data: ARRAY MaxBytes OF CHAR; location: ARRAY Slots OF Location;
		blocks: ARRAY Slots OF Block; sections: SIGNED32;
		patches: ARRAY 4096 OF Patch; count, used: SIGNED32;

		PROCEDURE Section*(slot: SIGNED32; kind, fixed, align, size: SIGNED64): BOOLEAN;
		BEGIN
			IF (fixed # 0) OR (align > 4096) OR ((align > 0) & (Base MOD align # 0)) OR
				(sections = Slots) OR (size > MaxBytes-used) THEN RETURN FALSE END;
			IF kind <= 2 THEN blocks[sections].group := SIGNED32(kind) (* entry, init, exit *)
			ELSIF size = 0 THEN blocks[sections].group := 4
			ELSE blocks[sections].group := 3 END;
			blocks[sections].kind := SIGNED32(kind); blocks[sections].align := SIGNED32(align); blocks[sections].start := used; blocks[sections].size := SIGNED32(size);
			location[slot].section := sections; location[slot].offset := 0; INC(sections); INC(used,SIGNED32(size));
			RETURN TRUE
		END Section;

		PROCEDURE Alias*(slot: SIGNED32; offset: SIGNED64);
		BEGIN location[slot].section := sections-1; location[slot].offset := SIGNED32(offset) END Alias;

		PROCEDURE Resident*(slot: SIGNED32; address: ADDRESS);
		BEGIN location[slot].resident := address END Resident;

		PROCEDURE Byte*(offset: SIGNED64; ch: CHAR);
		BEGIN data[blocks[sections-1].start+offset] := ch END Byte;

		PROCEDURE Remember*(slot: SIGNED32; mode, at, width, addend: SIGNED64): BOOLEAN;
		BEGIN
			IF count = LEN(patches) THEN RETURN FALSE END;
			patches[count].slot := slot; patches[count].relative := mode = 1;
			patches[count].section := sections-1; patches[count].at := SIGNED32(at); patches[count].width := SIGNED32(width);
			patches[count].addend := addend; INC(count); RETURN TRUE
		END Remember;

		(* AMD64 emits little-endian, unscaled byte-aligned patch fields.
		   Compute S+A or S+A-P, checking representability before truncation. *)
		PROCEDURE Apply(base: SIGNED64): BOOLEAN;
		VAR i, j, width, at, slot, section: SIGNED32; value, delta, a, limit: SIGNED64;
		BEGIN
			FOR i := 0 TO count-1 DO
				slot := patches[i].slot; section := patches[i].section;
				delta := location[slot].resident;
				IF delta = 0 THEN delta := base+blocks[location[slot].section].target+location[slot].offset END;
				a := patches[i].addend;
				IF patches[i].relative THEN DEC(delta, base+blocks[section].target+patches[i].at) END;
				IF ((delta > 0) & (a > MAX(SIGNED64)-delta)) OR ((delta < 0) & (a < MIN(SIGNED64)-delta)) THEN RETURN FALSE END;
				value := delta+a; width := patches[i].width;
				IF width < 64 THEN
					IF patches[i].relative THEN
						limit := LSH(SIGNED64(1),width-1); IF (value < -limit) OR (value >= limit) THEN RETURN FALSE END
					ELSIF (value < 0) OR (value >= LSH(SIGNED64(1),width)) THEN RETURN FALSE END
				END;
				at := blocks[section].start+patches[i].at;
				FOR j := 0 TO width DIV 8-1 DO
					data[at+j] := CHR(value MOD 256); value := LSH(value,-8)
				END
			END;
			RETURN TRUE
		END Apply;

		PROCEDURE Place(i: SIGNED32; VAR pos: SIGNED32): BOOLEAN;
		BEGIN
			IF blocks[i].align > 1 THEN INC(pos,(-pos) MOD blocks[i].align) END;
			IF blocks[i].size > MaxBytes-pos THEN RETURN FALSE END;
			blocks[i].target := pos; INC(pos,blocks[i].size); RETURN TRUE
		END Place;

		PROCEDURE Write*(): BOOLEAN;
		VAR i, group, pos: SIGNED32; padding: ARRAY Page OF CHAR;
		BEGIN
			pos := 0;
			FOR i := 0 TO LEN(padding)-1 DO padding[i] := 0X END;
			FOR group := 0 TO 4 DO FOR i := 0 TO sections-1 DO
				IF (blocks[i].group = group) & ~Place(i,pos) THEN RETURN FALSE END
			END END;
			IF ~Apply(Base) THEN RETURN FALSE END;
			pos := 0;
			FOR group := 0 TO 4 DO FOR i := 0 TO sections-1 DO
				IF blocks[i].group = group THEN
					IF KernelIO.WriteAll(1,padding,blocks[i].target-pos) # 0 THEN RETURN FALSE END;
					IF KernelIO.WriteRange(1,data,blocks[i].start,blocks[i].size) # 0 THEN RETURN FALSE END;
					pos := blocks[i].target+blocks[i].size
				END
			END END;
			RETURN TRUE
		END Write;

		(* One synchronous, trusted call. Reserve low addresses for Fox absolute32
		   relocations; the kernel chooses the actual base without MAP_FIXED. *)
		PROCEDURE Invoke*(slot: SIGNED32; CONST plan: ARRAY OF Initializer; modules,signature: SIGNED32;
			CONST operands: Args.List; VAR status: SIGNED32): BOOLEAN;
		TYPE Run = PROCEDURE(): SIGNED32; Command = PROCEDURE(CONST args: Args.List): SIGNED32; Init = PROCEDURE;
		VAR i, kind, pos, codeEnd, constEnd, entry: SIGNED32; base: SIGNED64;
			call: Run; dispatch: Command; address: ADDRESS; init: Init; ok: BOOLEAN; body, stub: SIGNED32;
			previous: Args.List; roots: Roots.Range;
			#IF KERNEL_WIDE_SHELL THEN
			context: Commands.Context;
			#END
		BEGIN
			#IF KERNEL_WIDE_SHELL THEN
			IF signature = Names.Context THEN
				context := KernelContextCall.Open(operands); IF context = NIL THEN RETURN FALSE END
			ELSIF (signature # Names.Typed) & (signature # Names.Plain) & (signature # Names.Status) THEN RETURN FALSE END;
			#ELSE
			IF (signature # Names.Typed) & (signature # Names.Plain) & (signature # Names.Status) THEN RETURN FALSE END;
			#END
			entry := location[slot].section;
			IF (blocks[entry].kind # 4) OR (location[slot].offset >= blocks[entry].size) THEN RETURN FALSE END;
			(* A static @BodyStub is a fall-through fragment, not a procedure.
			   Validate each pair now; call only its ordinary @Body procedure. *)
			FOR i := 0 TO modules-1 DO
				IF (plan[i].body < 0) # (plan[i].stub < 0) THEN RETURN FALSE END;
				IF plan[i].body >= 0 THEN
					body := location[plan[i].body].section; stub := location[plan[i].stub].section;
					IF (blocks[body].kind # 3) OR (blocks[stub].kind # 1) OR (blocks[body].size = 0) THEN RETURN FALSE END;
					blocks[body].initializer := TRUE; blocks[stub].initializer := TRUE
				END
			END;
			pos := 0;
			FOR i := 0 TO sections-1 DO
				IF ((blocks[i].kind < 4) & ~blocks[i].initializer) OR ((blocks[i].align > 1) & (Page MOD blocks[i].align # 0)) THEN RETURN FALSE END
			END;
			(* ObjectFile kinds: 4 = code, 6 = const, 5 = data. *)
			FOR kind := 0 TO 2 DO
				FOR i := 0 TO sections-1 DO
					IF ((kind = 0) & ((blocks[i].kind = 4) OR (blocks[i].kind = 3))) OR
						((kind = 1) & ((blocks[i].kind = 6) OR (blocks[i].kind = 1))) OR
						((kind = 2) & (blocks[i].kind = 5)) THEN IF ~Place(i,pos) THEN RETURN FALSE END END
				END;
				INC(pos,(-pos) MOD Page);
				IF kind = 0 THEN codeEnd := pos ELSIF kind = 1 THEN constEnd := pos END
			END;
			base := Sys.Call6(9,0,pos,3,62H,-1,0); (* mmap RW, private anonymous, MAP_32BIT *)
			IF base < 0 THEN RETURN FALSE END;
			ok := Apply(base);
			IF ok THEN
				FOR i := 0 TO sections-1 DO
					IF blocks[i].size > 0 THEN SYSTEM.MOVE(ADDRESS OF data[blocks[i].start],base+blocks[i].target,blocks[i].size) END
				END;
				ok := (constEnd = codeEnd) OR (Sys.Call3(10,base+codeEnd,constEnd-codeEnd,1) = 0);
				ok := ok & (Sys.Call3(10,base,codeEnd,5) = 0); (* code is RX before invocation *)
				IF ok & (pos > constEnd) THEN ok := Roots.Add(roots,base+constEnd,base+pos) END;
				IF ok THEN
					#IF KERNEL_WIDE_SHELL THEN
					KernelLoadedWorkers.Open(base,base+codeEnd);
					#END
					FOR i := 0 TO modules-1 DO
						IF plan[i].body >= 0 THEN
							init := SYSTEM.VAL(Init,base+blocks[location[plan[i].body].section].target); init()
						END
					END;
					address := base+blocks[entry].target+location[slot].offset;
					IF signature # Names.Status THEN previous := operands; Args.Swap(previous) END;
					IF signature = Names.Typed THEN dispatch := SYSTEM.VAL(Command,address); status := dispatch(operands)
					ELSIF signature = Names.Plain THEN init := SYSTEM.VAL(Init,address); init(); status := 0
					#IF KERNEL_WIDE_SHELL THEN
					ELSIF signature = Names.Context THEN KernelContextCall.Invoke(address,context)
					#END
					ELSE call := SYSTEM.VAL(Run,address); status := call() END;
					#IF KERNEL_WIDE_SHELL THEN
					KernelLoadedWorkers.Drain;
					IF signature = Names.Context THEN status := KernelContextCall.Finish(context) END;
					#END
					IF signature # Names.Status THEN Args.Swap(previous) END;
					IF (pos > constEnd) & ~Roots.Remove(roots) THEN HALT(106) END
				END
			END;
			RETURN (Sys.Call3(11,base,pos,0) = 0) & ok
		END Invoke;
	END Image;

END KernelRawImages.

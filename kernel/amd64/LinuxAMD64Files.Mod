MODULE LinuxAMD64Files;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Sys := LinuxAMD64Syscalls;

CONST ReadOnly* = 0; ReadWrite* = 2; Create* = 40H; Exclusive* = 80H; Truncate* = 200H;
	NonBlocking* = 800H; Directory* = 10000H; CloseOnExec* = 80000H; PathOnly* = 200000H;
	Interrupted = -4; Invalid = -22; AtCwd = -100;
	Openat = 257; Mkdirat = 258; Fstatat = 262; Unlinkat = 263; Renameat = 264;
	CloseFd = 3; Fstat = 5; Pread = 17; Pwrite = 18;
	Regular = 8;

TYPE Status* = RECORD device*,inode*: UNSIGNED64; bytes*,modified*,modifiedNanos*: SIGNED64; mode*: UNSIGNED32 END;
	(* Linux UAPI asm/stat.h; corresponding hosted layout: A2 Linux.Unix.Status. *)
	RawStat = RECORD
		dev,ino,nlink: UNSIGNED64;
		mode,uid,gid,padding: UNSIGNED32;
		rdev: UNSIGNED64;
		size,blockSize,blocks,atime,atimeNanos,mtime,mtimeNanos,ctime,ctimeNanos: SIGNED64;
		unused: ARRAY 3 OF SIGNED64
	END;

PROCEDURE ValidName(CONST path: ARRAY OF CHAR): BOOLEAN;
VAR n: SIGNED64;
BEGIN
	n := 0; WHILE (n < LEN(path)) & (path[n] # 0X) DO INC(n) END;
	RETURN (n > 0) & (n < LEN(path))
END ValidName;

PROCEDURE OpenAt*(dir: SIGNED32; CONST path: ARRAY OF CHAR; flags: SIGNED32; mode: UNSIGNED32): SIGNED64;
VAR result: SIGNED64;
BEGIN
	IF ~ValidName(path) THEN RETURN Invalid END;
	REPEAT result := Sys.Call6(Openat,dir,ADDRESS OF path[0],flags,mode,0,0) UNTIL result # Interrupted;
	RETURN result
END OpenAt;

PROCEDURE Open*(CONST path: ARRAY OF CHAR; flags: SIGNED32; mode: UNSIGNED32): SIGNED64;
BEGIN RETURN OpenAt(AtCwd,path,flags,mode) END Open;

PROCEDURE MakeDirectory*(CONST path: ARRAY OF CHAR; mode: UNSIGNED32): SIGNED64;
BEGIN
	IF ~ValidName(path) THEN RETURN Invalid END;
	RETURN Sys.Call3(Mkdirat,AtCwd,ADDRESS OF path[0],mode)
END MakeDirectory;

PROCEDURE UnlinkAt*(dir: SIGNED32; CONST path: ARRAY OF CHAR): SIGNED64;
BEGIN
	IF ~ValidName(path) THEN RETURN Invalid END;
	RETURN Sys.Call3(Unlinkat,dir,ADDRESS OF path[0],0)
END UnlinkAt;

PROCEDURE RenameAt*(dir: SIGNED32; CONST old,new: ARRAY OF CHAR): SIGNED64;
BEGIN
	IF ~ValidName(old) OR ~ValidName(new) THEN RETURN Invalid END;
	RETURN Sys.Call6(Renameat,dir,ADDRESS OF old[0],dir,ADDRESS OF new[0],0,0)
END RenameAt;

(* Do not retry close after EINTR: Linux has already released the fd number. *)
PROCEDURE Close*(fd: SIGNED32): SIGNED64;
BEGIN RETURN Sys.Call3(CloseFd,fd,0,0) END Close;

PROCEDURE DecodeStat(CONST raw: RawStat; VAR status: Status);
BEGIN
	status.device := raw.dev; status.inode := raw.ino; status.mode := raw.mode;
	status.bytes := raw.size; status.modified := raw.mtime; status.modifiedNanos := raw.mtimeNanos
END DecodeStat;

PROCEDURE Stat*(fd: SIGNED32; VAR status: Status): SIGNED64;
VAR raw: RawStat; result: SIGNED64;
BEGIN
	REPEAT result := Sys.Call3(Fstat,fd,ADDRESS OF raw,0) UNTIL result # Interrupted;
	IF result = 0 THEN DecodeStat(raw,status) END;
	RETURN result
END Stat;

PROCEDURE StatEntry*(dir: SIGNED32; CONST name: ARRAY OF CHAR; VAR status: Status): SIGNED64;
CONST NoFollow = 100H;
VAR raw: RawStat; result: SIGNED64;
BEGIN
	IF ~ValidName(name) THEN RETURN Invalid END;
	REPEAT result := Sys.Call6(Fstatat,dir,ADDRESS OF name[0],ADDRESS OF raw,NoFollow,0,0) UNTIL result # Interrupted;
	IF result = 0 THEN DecodeStat(raw,status) END;
	RETURN result
END StatEntry;

PROCEDURE IsRegular*(CONST status: Status): BOOLEAN;
BEGIN RETURN status.mode DIV 1000H MOD 16 = Regular END IsRegular;

PROCEDURE Valid(limit,start,count,position: SIGNED64): BOOLEAN;
BEGIN
	RETURN (start >= 0) & (start <= limit) & (count >= 0) & (count <= limit-start) &
		(position >= 0) & (count <= MAX(SIGNED64)-position)
END Valid;

(* Return byte counts or negative errno, without moving the open file's
   shared offset. Linux pwrite is not positional on O_APPEND descriptors. *)
PROCEDURE ReadAt*(fd: SIGNED32; VAR buf: ARRAY OF CHAR; start,count,position: SIGNED64): SIGNED64;
VAR result: SIGNED64;
BEGIN
	IF ~Valid(LEN(buf),start,count,position) THEN RETURN Invalid END;
	IF count = 0 THEN RETURN 0 END;
	REPEAT result := Sys.Call6(Pread,fd,ADDRESS OF buf[start],count,position,0,0) UNTIL result # Interrupted;
	RETURN result
END ReadAt;

PROCEDURE WriteAt*(fd: SIGNED32; CONST buf: ARRAY OF CHAR; start,count,position: SIGNED64): SIGNED64;
VAR result: SIGNED64;
BEGIN
	IF ~Valid(LEN(buf),start,count,position) THEN RETURN Invalid END;
	IF count = 0 THEN RETURN 0 END;
	REPEAT result := Sys.Call6(Pwrite,fd,ADDRESS OF buf[start],count,position,0,0) UNTIL result # Interrupted;
	RETURN result
END WriteAt;

END LinuxAMD64Files.

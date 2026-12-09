MODULE Clock;
(* SPDX-License-Identifier: GPL-3.0-only *)
(* UTC backend for the A2 Clock.Get and packed date/time contract from
   Unix.Clock.Mod (Pieter Muller, ETH Zurich, 2001). *)

IMPORT SYSTEM, Sys := LinuxAMD64Syscalls;

CONST ClockGettime = 228; ClockNanosleep = 230; Realtime = 0; Monotonic = 1; TimerAbsTime = 1;
	SecondsPerDay = 86400; DaysPerCycle = 146097;
	FirstSecond = -2208988800; LastSecond = 253402300799;
	Epoch2000 = 10957; (* days from 1970-01-01 to 2000-01-01 *)

TYPE Timespec = RECORD sec,nsec: SIGNED64 END;

PROCEDURE Leap(year: SIGNED32): BOOLEAN;
BEGIN RETURN (year MOD 4 = 0) & ((year MOD 100 # 0) OR (year MOD 400 = 0)) END Leap;

PROCEDURE MonthDays(year,month: SIGNED32): SIGNED32;
BEGIN
	CASE month OF
		2: IF Leap(year) THEN RETURN 29 ELSE RETURN 28 END
		| 4,6,9,11: RETURN 30
	ELSE RETURN 31
	END
END MonthDays;

(* The 400-year cycle begins at 2000; DIV and MOD also handle dates before
   that epoch. Walk at most one cycle, then pack the A2 time and date. *)
PROCEDURE FromUnix*(seconds: SIGNED64; VAR time,date: SIGNED32): BOOLEAN;
VAR days,secondsOfDay: SIGNED64; year,month,left,n: SIGNED32;
BEGIN
	time := 0; date := 0;
	IF (seconds < FirstSecond) OR (seconds > LastSecond) THEN RETURN FALSE END;
	days := seconds DIV SecondsPerDay-Epoch2000;
	year := 2000+400*SIGNED32(days DIV DaysPerCycle); left := SIGNED32(days MOD DaysPerCycle);
	LOOP
		n := 365; IF Leap(year) THEN INC(n) END;
		IF left < n THEN EXIT END;
		DEC(left,n); INC(year)
	END;
	month := 1;
	LOOP
		n := MonthDays(year,month);
		IF left < n THEN EXIT END;
		DEC(left,n); INC(month)
	END;
	secondsOfDay := seconds MOD SecondsPerDay;
	time := SIGNED32(secondsOfDay DIV 3600*4096 + secondsOfDay DIV 60 MOD 60*64 + secondsOfDay MOD 60);
	date := (year-1900)*512 + month*32 + left+1;
	RETURN TRUE
END FromUnix;

PROCEDURE Get*(VAR time,date: SIGNED32);
VAR now: Timespec; result: SIGNED64;
BEGIN
	result := Sys.Call3(ClockGettime,Realtime,ADDRESS OF now,0);
	IF (result # 0) OR ~FromUnix(now.sec,time,date) THEN HALT(112) END
END Get;

PROCEDURE MonotonicMillis*(): SIGNED64;
VAR now: Timespec;
BEGIN
	IF Sys.Call3(ClockGettime,Monotonic,ADDRESS OF now,0) # 0 THEN HALT(112) END;
	RETURN now.sec*1000 + now.nsec DIV 1000000
END MonotonicMillis;

(* System.Wait accepts positive SIGNED32 milliseconds. Wait against an
   absolute monotonic deadline so retries after signals don't extend it. *)
PROCEDURE SleepMillis*(milliseconds: SIGNED32): SIGNED64;
VAR deadline: Timespec; result: SIGNED64;
BEGIN
	IF milliseconds <= 0 THEN RETURN 0 END;
	result := Sys.Call3(ClockGettime,Monotonic,ADDRESS OF deadline,0);
	IF result # 0 THEN RETURN result END;
	INC(deadline.nsec,SIGNED64(milliseconds)*1000000);
	INC(deadline.sec,deadline.nsec DIV 1000000000); deadline.nsec := deadline.nsec MOD 1000000000;
	REPEAT result := Sys.Call6(ClockNanosleep,Monotonic,TimerAbsTime,ADDRESS OF deadline,0,0,0) UNTIL result # -4;
	RETURN result
END SleepMillis;

END Clock.

@echo off
rem build axfb.sys (cl/link with the DDK makefile.def Alpha flags) and install it
set PATH=C:\VC98\BIN;%PATH%
set INCLUDE=C:\DDK\SRC\VIDEO\INC;C:\DDK\INC;C:\MSTOOLS\INCLUDE;C:\VC98\INCLUDE
set LIB=
cd \WORK\AXFB
echo === cl > AXFB.LOG
cl -nologo /c /Ze /Zl /Zp8 /Gy /GF /W3 /Oxs -DALPHA=1 -D_ALPHA_=1 -DNO_EXT_KEYS -DCONDITION_HANDLING=1 -DNT_UP=1 -DNT_INST=0 -DWIN32=100 -D_NT1X_=100 -DWINNT=1 -D_WIN32_WINNT=0x0400 -DWIN32_LEAN_AND_MEAN=1 -DDEVL=1 -DFPO=1 -DDBG=1 -D__stdcall= -D__cdecl= AXFB.C >> AXFB.LOG 2>&1
echo === link >> AXFB.LOG
link -nologo -MERGE:_PAGE=PAGE -MERGE:_TEXT=.text -NODEFAULTLIB -driver -align:0x20 -subsystem:native,4.00 -base:0x10000 -entry:DriverEntry -machine:ALPHA -out:AXFB.SYS AXFB.OBJ C:\DDK\LIB\ALPHA\FREE\VIDEOPRT.LIB C:\DDK\LIB\ALPHA\FREE\LIBCNTPR.LIB >> AXFB.LOG 2>&1
if not exist AXFB.SYS goto fail
copy AXFB.SYS C:\WINNT\SYSTEM32\DRIVERS\AXFB.SYS >> AXFB.LOG 2>&1
regedit /s C:\WORK\AXFB\AXFB.REG
echo === installed >> AXFB.LOG
goto end
:fail
echo === build failed >> AXFB.LOG
:end

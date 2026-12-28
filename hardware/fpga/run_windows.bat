@echo off
rem run_windows.bat - Runs the Vivado build and all simulations from the command prompt
rem
rem     cd /d C:\fpga\rv-sparsemac
rem     hardware\fpga\run_windows.bat              every step
rem     hardware\fpga\run_windows.bat questa       one step: build, rtl, netlist or questa
rem
rem Steps
rem     build     synthesis, implementation, timing reports, bitstream   (build.tcl)
rem     rtl       the board design in the Vivado simulator, 3 images     (sim.tcl)
rem     questa    every testbench in QuestaSim                           (run_all.do)
rem     netlist   the netlist after synthesis, 1 image, the slowest step (sim.tcl)
rem
rem The tools are searched in the PATH and in the usual folders of every drive. If they are
rem somewhere else, set VIVADO_BIN or QUESTA_BIN to the folder with vivado.bat or vsim.exe.
rem
rem The result of the last run is in build\cmd_logs\result.txt. All logs and reports are
rem packed into build\vivado_results.zip. A step that fails does not stop the next ones,
rem but rtl and netlist need the project that build makes.

setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0..\.."
set "STEP=%~1"
if not defined STEP set "STEP=all"
set "KNOWN="
for %%S in (all build rtl questa netlist) do if /i "%STEP%"=="%%S" set "KNOWN=1"
if not defined KNOWN (
    echo Unknown step "%STEP%". Use build, rtl, questa, netlist or no argument.
    exit /b 2
)
if not exist hardware\third_party\picorv32\picorv32.v (
    echo PicoRV32 is missing. Run in this folder: git submodule update --init
    exit /b 2
)

rem ---------------- find the tools ----------------
if not defined VIVADO_BIN for %%F in (vivado.bat) do if not "%%~$PATH:F"=="" set "VIVADO_BIN=%%~dp$PATH:F"
if not defined QUESTA_BIN for %%F in (vsim.exe) do if not "%%~$PATH:F"=="" set "QUESTA_BIN=%%~dp$PATH:F"
for %%D in (C D E F G) do (
    if not defined VIVADO_BIN if exist "%%D:\Xilinx\Vivado\2019.2\bin\vivado.bat" set "VIVADO_BIN=%%D:\Xilinx\Vivado\2019.2\bin"
    if not defined QUESTA_BIN if exist "%%D:\questasim64_2024.1\win64\vsim.exe" set "QUESTA_BIN=%%D:\questasim64_2024.1\win64"
    if not defined QUESTA_BIN for /d %%Q in ("%%D:\questasim*") do if exist "%%~Q\win64\vsim.exe" set "QUESTA_BIN=%%~Q\win64"
)
echo Vivado:    %VIVADO_BIN%
echo QuestaSim: %QUESTA_BIN%

set "LOGS=build\cmd_logs"
if not exist %LOGS% mkdir %LOGS%
set "RESULT=%LOGS%\result.txt"
echo ---- %DATE% %TIME%, step: %STEP% ----> %RESULT%
set "BAD=0"

rem ---------------- build ----------------
set "RUN="
if /i "%STEP%"=="all" set "RUN=1"
if /i "%STEP%"=="build" set "RUN=1"
if defined RUN (
    if not defined VIVADO_BIN (
        call :note build "FAILED: Vivado was not found"
    ) else (
        echo.
        echo ==== build: synthesis and implementation ====
        if exist build\nexys_a7\reports\summary.txt del build\nexys_a7\reports\summary.txt
        call "!VIVADO_BIN!\vivado.bat" -mode batch -notrace -nojournal -log %LOGS%\build.log -source hardware/fpga/vivado/build.tcl
        findstr /c:"TIMING MET at 50 MHz" %LOGS%\build.log >nul 2>&1
        if errorlevel 1 (
            call :note build "FAILED: see build\cmd_logs\build.log"
        ) else (
            call :note build "PASS: bitstream made, timing met"
        )
    )
)

rem ---------------- board design, RTL ----------------
set "RUN="
if /i "%STEP%"=="all" set "RUN=1"
if /i "%STEP%"=="rtl" set "RUN=1"
if defined RUN call :sim rtl

rem ---------------- QuestaSim ----------------
set "RUN="
if /i "%STEP%"=="all" set "RUN=1"
if /i "%STEP%"=="questa" set "RUN=1"
if defined RUN (
    if not defined QUESTA_BIN (
        call :note questa "FAILED: QuestaSim was not found"
    ) else (
        echo.
        echo ==== questa: every testbench ====
        if exist build\questa\*.log del /q build\questa\*.log
        "!QUESTA_BIN!\vsim.exe" -c -do "do hardware/fpga/questa/run_all.do; quit -f" < nul
        for %%T in (mac sparse_dot sparse_mlp zero_skip budget pcpi board) do (
            findstr /c:"PASS:" build\questa\%%T.log >nul 2>&1
            if errorlevel 1 (
                call :note "questa %%T" "FAILED: see build\questa\%%T.log"
            ) else (
                call :note "questa %%T" "PASS"
            )
        )
    )
)

rem ---------------- netlist after synthesis ----------------
set "RUN="
if /i "%STEP%"=="all" set "RUN=1"
if /i "%STEP%"=="netlist" set "RUN=1"
if defined RUN call :sim synth

rem ---------------- pack the logs and reports ----------------
set "PACK=build\cmd_logs"
if exist build\nexys_a7\reports set "PACK=!PACK!,build\nexys_a7\reports"
if exist build\questa\*.log (
    if not exist %LOGS%\questa mkdir %LOGS%\questa
    copy /y build\questa\*.log %LOGS%\questa >nul
)
if exist build\vivado_results.zip del build\vivado_results.zip
powershell -NoProfile -Command "Compress-Archive -Path !PACK! -DestinationPath build\vivado_results.zip"

echo.
echo ================ results ================
type %RESULT%
if exist build\nexys_a7\reports\summary.txt (
    echo.
    type build\nexys_a7\reports\summary.txt
)
echo =========================================
if exist build\vivado_results.zip echo Logs and reports: %CD%\build\vivado_results.zip
if "%BAD%"=="0" (
    echo ALL STEPS PASSED
) else (
    echo %BAD% RESULTS FAILED
)
exit /b %BAD%

rem ---------------- one run of sim.tcl: rtl or synth ----------------
:sim
if not defined VIVADO_BIN (
    call :note "vivado sim %1" "FAILED: Vivado was not found"
    exit /b
)
if not exist build\nexys_a7\nexys_a7.xpr (
    call :note "vivado sim %1" "FAILED: no project, run the build step first"
    exit /b
)
echo.
echo ==== vivado simulation: %1 ====
call "%VIVADO_BIN%\vivado.bat" -mode batch -notrace -nojournal -log %LOGS%\sim_%1.log -source hardware/fpga/vivado/sim.tcl -tclargs %1
findstr /c:"PASS: the board design" %LOGS%\sim_%1.log >nul 2>&1
if errorlevel 1 (
    call :note "vivado sim %1" "FAILED: see build\cmd_logs\sim_%1.log"
) else (
    call :note "vivado sim %1" "PASS"
)
exit /b

rem ---------------- one line of result.txt ----------------
:note
echo %~1: %~2
echo %~1: %~2>> %RESULT%
set "TEXT=%~2"
if "%TEXT:~0,4%"=="FAIL" set /a BAD+=1
exit /b

@echo off
setlocal enabledelayedexpansion

cd /d "%~dp0"

set "VISE_INC="
if exist "G:\GitHub\VISE\sdk\include\vise.hpp" (
    set "VISE_INC=G:\GitHub\VISE\sdk\include"
) else if exist "%~dp0sdk\sdk\include\vise.hpp" (
    set "VISE_INC=%~dp0sdk\sdk\include"
) else (
    echo ERROR: Could not find VISE SDK headers ^(vise.hpp^).
    echo Checked:
    echo   G:\GitHub\VISE\sdk\include\vise.hpp
    echo   %~dp0sdk\sdk\include\vise.hpp
    pause
    exit /b 1
)

where cl >nul 2>nul
if errorlevel 1 (
    set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
    if not exist "!VSWHERE!" (
        echo ERROR: Visual Studio Installer / vswhere.exe not found.
        echo Install Visual Studio Build Tools with "Desktop development with C++".
        pause
        exit /b 1
    )
    set "VS_PATH="
    for /f "usebackq tokens=*" %%i in (`"!VSWHERE!" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do (
        set "VS_PATH=%%i"
    )
    if "!VS_PATH!"=="" (
        echo ERROR: Visual Studio C++ x64 Build Tools not found.
        echo Open Visual Studio Installer and add "Desktop development with C++".
        pause
        exit /b 1
    )
    call "!VS_PATH!\VC\Auxiliary\Build\vcvars64.bat" >nul
    if errorlevel 1 (
        echo ERROR: Failed to initialize x64 build environment.
        pause
        exit /b 1
    )
)

echo Using VISE SDK: %VISE_INC%
echo.
echo [1/2] Building and running tests\ammo.cpp ...
cl /nologo /std:c++20 /EHsc /I"%VISE_INC%" tests\ammo.cpp /Fe:test.exe
if errorlevel 1 (
    echo ERROR: Test build failed.
    pause
    exit /b 1
)
test.exe
if errorlevel 1 (
    echo ERROR: Tests failed.
    pause
    exit /b 1
)
del /q test.exe test.exp test.lib ammo.obj ammo.exp ammo.lib 2>nul

echo.
echo [2/2] Building plugins\outfit-bag-ammo.asi ...
if not exist plugins mkdir plugins
cl /nologo /std:c++20 /EHsc /O2 /MT /LD /I"%VISE_INC%" native\ammo.cpp /link /OUT:plugins\outfit-bag-ammo.asi
if errorlevel 1 (
    echo ERROR: Plugin build failed.
    pause
    exit /b 1
)
del /q ammo.obj ammo.exp ammo.lib plugins\outfit-bag-ammo.exp plugins\outfit-bag-ammo.lib 2>nul

echo.
echo SUCCESS: Built %~dp0plugins\outfit-bag-ammo.asi
pause

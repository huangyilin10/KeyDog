@echo off
setlocal EnableExtensions
pushd "%~dp0Windows" || exit /b 1
where node.exe >nul 2>nul || goto :node
where npm.cmd >nul 2>nul || goto :node
node -e "const [a,b]=process.versions.node.split('.').map(Number); process.exit(process.platform==='win32'&&['x64','arm64'].includes(process.arch)&&(a>22||a===22&&b>=12)?0:1)" || goto :node
if not exist "node_modules\electron\dist\electron.exe" goto :deps
node -e "const p=require('./package.json').dependencies; if(require('electron/package.json').version!==p.electron||require('koffi').version!==p.koffi) process.exit(1)" >nul 2>nul || goto :deps
goto :test
:deps
call npm.cmd ci --ignore-scripts --no-audit --no-fund || goto :error
call npm.cmd run runtime || goto :error
:test
call npm.cmd test || goto :error
call npm.cmd run check || goto :error
if /i "%~1"=="--check" goto :done
start "KeyDog" /D "%CD%" "%CD%\node_modules\electron\dist\electron.exe" "%CD%"
if errorlevel 1 goto :error
:done
popd
exit /b 0
:node
echo KeyDog needs Windows x64 or ARM64, Node.js 22.12+ and npm. Use a recent Node.js LTS.
:error
echo KeyDog could not start. See the first error above.
popd
exit /b 1

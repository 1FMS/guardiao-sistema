@echo off
rem Guardiao de Arquivos - instalar ou atualizar (nao precisa de administrador)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0instalar.ps1" %*
if errorlevel 1 pause

#!/usr/bin/python3

import subprocess
import io

def extract_version(spcomp):
	"""
	Extract version string from caption in SourcePawn compiler into a tuple.
	The string is hardcoded in `setcaption(void)` in `sourcepawn/compiler/parser.cpp`

	Returns None when the compiler cannot be executed (setup-sp's linux proxy
	is a shell script, which execve() rejects with ENOEXEC) or prints an
	unexpected caption.
	"""
	try:
		p = subprocess.Popen([spcomp], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
		caption = io.TextIOWrapper(p.stdout, encoding="utf-8", errors="replace").readline()
	except OSError:
		return None
	
	# extracts last element from output in format "SourcePawn Compiler major.minor.rev.patch"
	try:
		*_, version = caption.split()
		return tuple(map(int, version.split('.')))
	except ValueError:
		return None

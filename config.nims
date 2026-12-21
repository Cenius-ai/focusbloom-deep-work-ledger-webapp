# Compiler settings shared by every build of Focusbloom.
#
# release     : password hashing (PBKDF2) and HTML rendering stay fast; a debug
#               build spends >1s per login just on key derivation.
# useStdLib   : Jester uses the stdlib async server instead of the multithreaded
#               httpbeast backend. This app keeps one SQLite connection, so it
#               must serve requests from a single thread.
# stackTrace  : exception traces stay available in the server log.
switch("define", "release")
switch("define", "useStdLib")
switch("stackTrace", "on")
switch("opt", "speed")

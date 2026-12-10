# begin Nimble config (version 2)
when withDir(thisDir(), system.fileExists("nimble.paths")):
  include "nimble.paths"
# end Nimble config
--path:"../src"
--path:"../../truetypenim/src"
--define:"features.impressive.opengl"
--define:"features.impressive.nglfw"

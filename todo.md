### Have to do:
    - implement some sort of record type, or make the dictionaries act more like tables from Lua
    - have to finish the implementation of index expression parsing
    - implement for loops and foreach loops
    - sort out imports (function call or statement?)
    - improve nodes: seperate Expression and Statement node types? a single node type w/ no subtyping?
    - a proper internal error handling system?
        * what happens in the event of a failed memory allocation? how does the VM recover?
        * how does the interpreter shut down when there was an error in the code like out of bounds access
    - give the user interface a propper think
    - improve token scanning and white skipping

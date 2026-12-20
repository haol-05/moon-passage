///|
extern "js" fn read_file(path : String, max_bytes : Int32) -> String =
  #| (path, maxBytes) => {
  #|   try {
  #|     const fs = process.getBuiltinModule("node:fs");
  #|     const fd = fs.openSync(path, "r");
  #|     try {
  #|       const stat = fs.fstatSync(fd);
  #|       if (!stat.isFile()) return "0expected a regular file";
  #|       if (stat.size > maxBytes) return "0file exceeds 16 MiB";
  #|       const bytes = new Uint8Array(stat.size + 1);
  #|       let size = 0;
  #|       while (size < bytes.length) {
  #|         const n = fs.readSync(fd, bytes, size, bytes.length - size, null);
  #|         if (n === 0) break;
  #|         size += n;
  #|       }
  #|       if (size !== stat.size) return "0file length changed while reading";
  #|       return "1" + new TextDecoder("utf-8", { fatal: true }).decode(bytes.subarray(0, size));
  #|     } finally {
  #|       fs.closeSync(fd);
  #|     }
  #|   } catch (error) {
  #|     return "0" + error.message;
  #|   }
  #| }

///|
extern "js" fn write_line(fd : Int32, text : String) -> Unit =
  #| (fd, text) => {
  #|   const bytes = Buffer.from(text + "\n", "utf8");
  #|   const fs = process.getBuiltinModule("node:fs");
  #|   for (let offset = 0; offset < bytes.length;) {
  #|     offset += fs.writeSync(fd, bytes, offset, bytes.length - offset);
  #|   }
  #| }

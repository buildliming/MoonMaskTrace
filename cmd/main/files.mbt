///|
extern "js" fn read_file_bytes(
  path : String,
  on_error : (String) -> Unit,
) -> FixedArray[Byte] =
  #| (path, onError) => {
  #|   try {
  #|     return require('node:fs').readFileSync(path);
  #|   } catch (error) {
  #|     onError('Could not read input: ' + error.message);
  #|     return new Uint8Array(0);
  #|   }
  #| }

///|
fn read_file(path : String) -> Bytes raise CommandError {
  let mut failure : String? = None
  let data = read_file_bytes(path, fn(message) { failure = Some(message) })
  if failure is Some(message) {
    raise FileError(message)
  }
  data.unsafe_reinterpret_as_bytes()
}

///|
extern "js" fn write_file_bytes(
  input : String,
  output : String,
  data : Bytes,
) -> String =
  #| (input, output, data) => {
  #|   const fs = require('node:fs');
  #|   const path = require('node:path');
  #|   let directory;
  #|   let staged;
  #|   try {
  #|     const source = fs.statSync(input, { bigint: true });
  #|     const target = fs.statSync(output, { bigint: true, throwIfNoEntry: false });
  #|     if (target && source.dev === target.dev && source.ino === target.ino) {
  #|       return 'Input and output must be different files.';
  #|     }
  #|     directory = fs.mkdtempSync(path.join(path.dirname(path.resolve(output)), '.moonmasktrace-'));
  #|     staged = path.join(directory, 'output');
  #|     fs.writeFileSync(staged, data);
  #|     fs.renameSync(staged, output);
  #|     return '';
  #|   } catch (error) {
  #|     return 'Could not write output: ' + error.message;
  #|   } finally {
  #|     if (staged) { try { fs.unlinkSync(staged); } catch {} }
  #|     if (directory) { try { fs.rmdirSync(directory); } catch {} }
  #|   }
  #| }

///|
fn write_file(
  input : String,
  output : String,
  data : Bytes,
) -> Unit raise CommandError {
  let failure = write_file_bytes(input, output, data)
  if !failure.is_empty() {
    raise FileError(failure)
  }
}

///|
extern "js" fn report_error(message : String, code : Int32) -> Unit =
  #| (message, code) => {
  #|   console.error(message);
  #|   process.exitCode = code;
  #| }

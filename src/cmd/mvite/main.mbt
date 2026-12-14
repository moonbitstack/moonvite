///|
fn main {
  let args = @env.args()
  let slice : ArrayView[String] = if args.length() > 1 { args[1:] } else { [] }
  match (@cli.cli_spec().parse(slice) catch { _ => return }) {
    @mooncli.Outcome::Help(txt) => println(txt)
    @mooncli.Outcome::Version(v) => println(v)
    @mooncli.Outcome::Run(res) =>
      match res.subcommand() {
        Some((cmd, _)) => println("mvite \{cmd} ready")
        None => println(@cli.cli_spec().help())
      }
  }
}

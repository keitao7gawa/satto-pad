# Check the checked-in workflow configuration without triggering GitHub Actions.
require 'yaml'
def workflow(name)
  YAML.load_file(".github/workflows/#{name}.yml")
end

def events(workflow)
  workflow.fetch("on") { workflow.fetch(true) } # YAML 1.1 interprets "on" as true.
end

release = workflow("release")
raise "release must only run on manual dispatch" unless events(release).keys == ["workflow_dispatch"]
jobs = release.fetch("jobs")
job = jobs.fetch("release")
guard = job.fetch("if")
raise "release needs main and explicit publish confirmation" unless guard == "github.ref == 'refs/heads/main' && inputs.confirm == 'PUBLISH'"
raise "release must depend on verification" unless job.fetch("needs") == "verify"
reusable = jobs.fetch("verify")
unless reusable["uses"] == "./.github/workflows/verify.yml"
  raise 'release verification must use ./.github/workflows/verify.yml from the same revision'
end
verify = workflow("verify")
raise "verification lacks push, PR, local or release entrypoint" unless events(verify).keys.sort == %w[pull_request push workflow_call workflow_dispatch].sort
raise "verification requires read-only permissions" unless verify.fetch("permissions") == {"contents" => "read"}
raise "verification may not publish" if verify.to_s.match?(/contents.{0,8}write|action-gh-release|gh release|git push|create-dmg|secrets\./i)
puts "PASS: verify is read-only; public release requires an explicit manual decision on main"

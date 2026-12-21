require "xcodeproj"

project_path = File.expand_path("../Tickemo.xcodeproj", __dir__)
project = Xcodeproj::Project.open(project_path)

repo_url = "https://github.com/Jakubantalik/Libraries.dev"
product_name = "DistortionWavesKit"

package_ref = project.root_object.package_references.find { |p|
  p.respond_to?(:repositoryURL) && p.repositoryURL == repo_url
}

unless package_ref
  package_ref = project.new(Xcodeproj::Project::Object::XCRemoteSwiftPackageReference)
  package_ref.repositoryURL = repo_url
  package_ref.requirement = {
    "kind" => "branch",
    "branch" => "main",
  }
  project.root_object.package_references << package_ref
  puts "Added package reference #{repo_url} (branch: main)"
else
  puts "Package already referenced: #{repo_url}"
end

app_target = project.targets.find { |t| t.name == "Tickemo" }
raise "Tickemo target not found" unless app_target

dep = app_target.package_product_dependencies.find { |d| d.product_name == product_name }
unless dep
  dep = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
  dep.package = package_ref
  dep.product_name = product_name
  app_target.package_product_dependencies << dep
  puts "Added package product dependency #{product_name}"
end

frameworks = app_target.frameworks_build_phase
linked = frameworks.files.any? { |f| f.product_ref && f.product_ref.uuid == dep.uuid }
unless linked
  bf = project.new(Xcodeproj::Project::Object::PBXBuildFile)
  bf.product_ref = dep
  frameworks.files << bf
  puts "Linked #{product_name} into Frameworks build phase"
end

project.save
puts "Saved #{project_path}"

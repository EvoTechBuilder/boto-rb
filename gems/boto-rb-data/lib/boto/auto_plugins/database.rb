# frozen_string_literal: true

# Loaded by Boto::AutoPlugins, not by Zeitwerk (lib/boto/auto_plugins is ignored by the loader).
Boto::AutoPlugins.register(:database) do |project_dir|
  File.file?(File.join(project_dir, "config", "database.yml"))
end

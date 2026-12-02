# frozen_string_literal: true

# Archivos generados que el frontend necesita para compilar. No se versionan
# (ver .gitignore), así que deben existir antes de cualquier build de Vite.
task :generate_generated_frontend_files do
  warn "Exporting translations..."
  Rake::Task["i18n:js:export"].invoke

  warn "Generating JS routes..."
  Rake::Task["js:routes"].invoke
end

# Nombre anterior, mantenido por compatibilidad.
task before_assets_precompile: :generate_generated_frontend_files

# every time execute 'rake assets:precompile'
# run 'before_assets_precompile' first
Rake::Task["assets:precompile"].enhance ["generate_generated_frontend_files"]

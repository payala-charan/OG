namespace :users do
  desc "Create or promote an app admin. Usage: ADMIN_EMAIL=me@x.com ADMIN_PASSWORD=secret bin/rails users:ensure_admin"
  task ensure_admin: :environment do
    email = ENV.fetch("ADMIN_EMAIL", "payalacharan@gmail.com").strip.downcase
    password = ENV["ADMIN_PASSWORD"].presence

    user = User.find_or_initialize_by(email: email)
    if user.new_record? && password.nil?
      abort "ADMIN_PASSWORD is required to create #{email}"
    end
    if password
      user.password = password
      user.password_confirmation = password
    end
    user.role = :admin
    user.save!
    puts "#{email} is now an admin (id=#{user.id})#{' with updated password' if password}."
  end

  desc "Demote an app admin back to member. Usage: EMAIL=x@y.com bin/rails users:revoke_admin"
  task revoke_admin: :environment do
    user = User.find_by!(email: ENV.fetch("EMAIL").strip.downcase)
    user.update!(role: :member)
    puts "#{user.email} is now a member."
  end
end

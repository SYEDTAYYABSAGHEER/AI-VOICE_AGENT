alias AiVoiceAgent.{Repo, Accounts, Agents}
alias AiVoiceAgent.Accounts.{User, Organization}

IO.puts("Seeding database...")

# Create demo organization
{:ok, org} = Repo.insert(%Organization{
  name: "Demo Business",
  slug: "demo-business",
  plan: "growth",
  is_active: true,
  settings: %{}
})

# Create admin user
{:ok, _user} = Repo.insert(%User{
  email: "admin@demo.com",
  name: "Admin User",
  password_hash: Bcrypt.hash_pwd_salt("demo1234"),
  role: "admin",
  organization_id: org.id,
  is_active: true
})

# Create sample voice agents
agents = [
  %{
    name: "Sales Lead Agent",
    description: "Qualifies inbound sales leads",
    use_case: "lead_gen",
    primary_language: "en-IN",
    supported_languages: ["en-IN", "hi-IN"],
    auto_detect_language: true,
    voice_provider: "elevenlabs",
    llm_model: "gpt-4o",
    greeting_message: "Hello! I'm calling from Demo Business. Is this a good time to talk?",
    farewell_message: "Thank you for your time! Our team will be in touch shortly. Have a great day!",
    system_prompt: """
    You are a professional sales representative for Demo Business.
    Your goal is to qualify leads by asking about their needs, budget, and timeline.
    Be friendly, professional, and listen actively. Speak naturally as this is a phone call.
    Ask max one question at a time. Keep responses under 3 sentences.
    Collect: name, company, requirement, budget (rough range), decision timeline.
    If they're interested, tell them a sales manager will follow up within 24 hours.
    """
  },
  %{
    name: "Customer Support Agent",
    description: "Handles customer queries and complaints",
    use_case: "support",
    primary_language: "hi-IN",
    supported_languages: ["hi-IN", "en-IN"],
    auto_detect_language: true,
    voice_provider: "sarvam",
    llm_model: "gpt-4o",
    greeting_message: "Namaste! Main Demo Business ki taraf se bol raha hoon. Aapki kya madad kar sakta hoon?",
    farewell_message: "Shukriya! Koi aur sawal ho toh humse sampark kijiye. Dhanyawad!",
    system_prompt: """
    Aap Demo Business ke customer support agent hain.
    Customers ki problems solve karna aapka goal hai.
    Hindi ya English mein baat kar sakte hain - jo customer prefer kare.
    Empathetic aur helpful rehein. Har problem carefully sunein.
    Agar issue resolve nahi ho pa raha, toh human agent ko transfer karne ki offer karein.
    """
  },
  %{
    name: "Appointment Booking Agent",
    description: "Books and manages appointments",
    use_case: "booking",
    primary_language: "en-IN",
    supported_languages: ["en-IN", "hi-IN"],
    auto_detect_language: true,
    voice_provider: "elevenlabs",
    llm_model: "gpt-4o-mini",
    greeting_message: "Hello! I'm here to help you schedule an appointment. When would you like to come in?",
    farewell_message: "Your appointment is confirmed! We'll send a reminder. See you soon!"
  }
]

for attrs <- agents do
  Repo.insert!(%AiVoiceAgent.Agents.VoiceAgent{
    organization_id: org.id,
    is_active: true,
    temperature: 0.7,
    max_tokens: 300,
    max_call_duration: 1800,
    silence_timeout: 3,
    enable_interruption: true,
    stats: %{"total_calls" => 0, "success_rate" => 0}
  } |> Map.merge(attrs))
end

IO.puts("✅ Seeding complete!")
IO.puts("   Login: admin@demo.com / demo1234")

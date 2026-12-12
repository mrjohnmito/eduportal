import { createClient } from 'npm:@supabase/supabase-js@2'
import { corsHeaders } from 'npm:@supabase/supabase-js@2/cors'
import { z } from 'npm:zod@3'

const BodySchema = z.object({
  schoolId: z.string().uuid().optional(),
  accessCode: z.string().trim().min(4).max(50),
})

const headers = { ...corsHeaders, 'Content-Type': 'application/json' }

async function createAuthPassword(teacherId: string, accessCode: string): Promise<string> {
  const input = new TextEncoder().encode(`${teacherId}:${accessCode}`)
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', input))
  const hash = Array.from(digest, byte => byte.toString(16).padStart(2, '0')).join('')
  return `Tp${hash}1!`
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })

  try {
    const parsed = BodySchema.safeParse(await req.json())
    if (!parsed.success) return new Response(JSON.stringify({ valid: false }), { status: 400, headers })

    const { schoolId } = parsed.data
    const accessCode = parsed.data.accessCode.toUpperCase()
    const admin = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
    )
    let teacherQuery = admin
      .from('teachers')
      .select('id, name, school_id, auth_user_id')
      .eq('access_code', accessCode.trim())
    if (schoolId) teacherQuery = teacherQuery.eq('school_id', schoolId)
    const { data: teachers, error } = await teacherQuery.limit(2)
    const teacher = teachers?.length === 1 ? teachers[0] : null

    if (error) throw error
    if (!teacher) return new Response(JSON.stringify({ valid: false }), { headers })

    if (!schoolId) {
      return new Response(JSON.stringify({
        valid: true,
        teacher: { id: teacher.id, name: teacher.name, schoolId: teacher.school_id },
      }), { headers })
    }

    const authEmail = `teacher-${teacher.id}@eduportal.invalid`
    const authPassword = await createAuthPassword(teacher.id, accessCode)
    let authUserId = teacher.auth_user_id
    if (!authUserId) {
      const { data: created, error: createError } = await admin.auth.admin.createUser({
        email: authEmail,
        password: authPassword,
        email_confirm: true,
        user_metadata: { teacher_id: teacher.id, teacher_name: teacher.name, school_id: teacher.school_id },
      })
      if (createError && !createError.message.toLowerCase().includes('already')) {
        throw createError
      }
      authUserId = created.user?.id
      if (!authUserId) {
        const { data: users, error: listError } = await admin.auth.admin.listUsers({ perPage: 1000 })
        if (listError) throw listError
        authUserId = users.users.find(user => user.email === authEmail)?.id
      }
      if (!authUserId) throw new Error('Unable to provision teacher account')

      const { error: updateError } = await admin
        .from('teachers')
        .update({ auth_user_id: authUserId })
        .eq('id', teacher.id)
        .eq('school_id', teacher.school_id)
      if (updateError) throw updateError
    }

    const { error: passwordError } = await admin.auth.admin.updateUserById(authUserId, {
      password: authPassword,
      user_metadata: { teacher_id: teacher.id, teacher_name: teacher.name, school_id: teacher.school_id },
    })
    if (passwordError) throw passwordError

    const { data: teacherRole, error: roleLookupError } = await admin
      .from('user_roles')
      .select('id')
      .eq('user_id', authUserId)
      .eq('role', 'teacher')
      .maybeSingle()
    if (roleLookupError) throw roleLookupError

    if (teacherRole) {
      const { error: roleUpdateError } = await admin
        .from('user_roles')
        .update({ school_id: teacher.school_id })
        .eq('id', teacherRole.id)
      if (roleUpdateError) throw roleUpdateError
    } else {
      const { error: roleInsertError } = await admin.from('user_roles').insert({
        user_id: authUserId, role: 'teacher', school_id: teacher.school_id,
      })
      if (roleInsertError) throw roleInsertError
    }

    return new Response(JSON.stringify({
      valid: true,
      email: authEmail,
      authPassword,
      teacher: { id: teacher.id, name: teacher.name, schoolId: teacher.school_id },
    }), { headers })
  } catch (error) {
    console.error('Teacher authentication failed:', error)
    return new Response(JSON.stringify({ valid: false, error: 'Server error' }), { status: 500, headers })
  }
})
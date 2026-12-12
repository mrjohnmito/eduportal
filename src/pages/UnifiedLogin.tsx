import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { supabase } from '@/integrations/supabase/client';
import { useSchool } from '@/contexts/SchoolContext';
import { useSelectedSchool } from '@/contexts/SelectedSchoolContext';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { useToast } from '@/hooks/use-toast';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { Building2, Check, Key, LockKeyhole, Shield, UserRound } from 'lucide-react';
import { motion } from 'framer-motion';
import { School } from '@/types/school';

function mapSchool(s: any): School {
  return {
    id: s.id,
    name: s.name,
    logoUrl: s.logo_url || undefined,
    schoolCode: s.school_code,
    subscriptionStatus: s.subscription_status,
    subscriptionExpiry: s.subscription_expiry || undefined,
    themeColor: s.theme_color || undefined,
    createdAt: s.created_at,
    isLocked: s.is_locked || false,
    activatedAt: s.activated_at || undefined,
  };
}

function schoolAccessError(school: School): string | null {
  if (school.isLocked) return 'This school has been locked by the administrator.';
  if (!school.subscriptionStatus) return "This school's subscription is inactive.";
  if (school.subscriptionExpiry && new Date(`${school.subscriptionExpiry}T23:59:59`) < new Date()) {
    return "This school's subscription has expired.";
  }
  return null;
}

export default function UnifiedLogin() {
  const navigate = useNavigate();
  const { toast } = useToast();
  const { login } = useSchool();
  const { setSelectedSchool } = useSelectedSchool();

  useDocumentTitle('Sign in');

  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [loading, setLoading] = useState(false);
  const [accessCode, setAccessCode] = useState('');
  const [teacherLoading, setTeacherLoading] = useState(false);

  const enterSchool = async (schoolId: string): Promise<School | null> => {
    const { data } = await supabase.from('schools').select('*').eq('id', schoolId).maybeSingle();
    if (!data) return null;
    const school = mapSchool(data);
    const err = schoolAccessError(school);
    if (err) {
      toast({ title: 'Access Denied', description: err, variant: 'destructive' });
      return null;
    }
    setSelectedSchool(school);
    return school;
  };

  const handleCredentialLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!email.trim() || !password) {
      toast({ title: 'Missing details', description: 'Enter your email and password.', variant: 'destructive' });
      return;
    }
    setLoading(true);
    try {
      // 1) Try platform (super admin) account first
      const { data: authData } = await supabase.auth.signInWithPassword({
        email: email.trim(),
        password,
      });

      if (authData?.user) {
        const { data: roleData } = await supabase
          .from('user_roles')
          .select('role')
          .eq('user_id', authData.user.id)
          .eq('role', 'super_admin')
          .maybeSingle();

        if (roleData) {
          toast({ title: 'Welcome, Super Admin!', description: 'Opening your dashboard.' });
          navigate('/super-admin');
          return;
        }
        await supabase.auth.signOut();
      }

      // 2) Try school admin credentials (resolved by email across all schools)
      const { data: verifyData } = await supabase.functions.invoke('verify-school-admin', {
        body: { email: email.trim().toLowerCase(), password },
      });

      if (verifyData?.valid && verifyData?.schoolId) {
        const school = await enterSchool(verifyData.schoolId);
        if (!school) return;

        const authenticated = await login(email.trim(), password);
        if (!authenticated) throw new Error('Admin authentication failed');
        toast({ title: `Welcome, Admin!`, description: `Signed in to ${school.name}.` });
        navigate('/dashboard');
        return;
      }

      if (verifyData?.error === 'weak_password') {
        toast({
          title: 'Password too weak',
          description: 'This school\'s admin password is too simple to sign in with. Ask the super admin to edit the school and set a stronger password (8+ characters with letters, numbers and a symbol).',
          variant: 'destructive',
        });
        return;
      }

      toast({ title: 'Login Failed', description: 'Invalid email or password.', variant: 'destructive' });
    } catch {
      toast({ title: 'Login Failed', description: 'An error occurred during login.', variant: 'destructive' });
    } finally {
      setLoading(false);
    }
  };

  const handleTeacherLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    if (accessCode.trim().length < 4) {
      toast({ title: 'Invalid Access Code', description: 'Enter your full access code.', variant: 'destructive' });
      return;
    }
    const normalizedAccessCode = accessCode.trim().toUpperCase();
    setTeacherLoading(true);
    try {
      const { data: authData, error: authError } = await supabase.functions.invoke('authenticate-teacher', {
        body: { accessCode: normalizedAccessCode },
      });
      if (authError) throw authError;
      if (!authData?.valid || !authData.teacher?.schoolId || !authData.teacher?.name) {
        toast({ title: 'Invalid Access Code', description: 'No teacher found with that code.', variant: 'destructive' });
        return;
      }

      const school = await enterSchool(authData.teacher.schoolId);
      if (!school) return;

      const { data: loginData, error: loginError } = await supabase.functions.invoke('authenticate-teacher', {
        body: { schoolId: authData.teacher.schoolId, accessCode: normalizedAccessCode },
      });
      if (loginError) throw loginError;
      if (!loginData?.valid || !loginData.email || !loginData.authPassword) {
        throw new Error('Teacher authentication failed');
      }

      const { error: signInError } = await supabase.auth.signInWithPassword({
        email: loginData.email,
        password: loginData.authPassword,
      });
      if (signInError) throw signInError;
      toast({ title: `Welcome, ${authData.teacher.name}!`, description: `Signed in to ${school.name}.` });
      navigate('/dashboard');
    } catch (error) {
      console.error('Teacher login verification failed:', error);
      toast({ title: 'Login Failed', description: 'Could not verify your access code.', variant: 'destructive' });
    } finally {
      setTeacherLoading(false);
    }
  };

  return (
    <main className="flex min-h-screen items-center justify-center overflow-hidden bg-[#f3f5f4] px-5 py-10">
      <div aria-hidden className="pointer-events-none fixed inset-0 bg-[radial-gradient(#dfe8e4_0.7px,transparent_0.7px)] [background-size:22px_22px] opacity-40" />
      <div className="relative w-full max-w-[340px]">
        <motion.div
          className="w-full"
          initial={{ opacity: 0, y: 12 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ duration: 0.4 }}
        >
          <div className="relative z-10 mx-auto -mb-7 h-[158px] w-[220px]">
            <svg viewBox="0 0 240 180" className="h-full w-full" role="img" aria-label="Student with glasses holding a login panel">
              <ellipse cx="120" cy="166" rx="53" ry="5" fill="#dfe6e2" />
              <path d="M91 96h58l25 47-24 13H90l-24-13z" fill="#5b9e91" />
              <path d="m96 107-24 27m72-27 24 27" fill="none" stroke="#e7ae85" strokeWidth="11" strokeLinecap="round" />
              <path d="M68 131c-6 1-9 5-8 10 1 5 6 8 11 6l7-4-3-11zM172 131c6 1 9 5 8 10-1 5-6 8-11 6l-7-4 3-11z" fill="#e7ae85" />
              <path d="M105 88h30v24h-30z" fill="#df9e76" />
              <path d="M83 49c0-28 15-42 38-42 27 0 42 17 42 42v25H83z" fill="#25252b" />
              <path d="M87 49c2-20 13-31 34-31 20 0 31 12 33 31l-5 30c-3 20-14 32-29 32-17 0-28-14-31-34z" fill="#e9b28a" />
              <path d="M80 51c2-27 17-44 42-44 26 0 44 17 43 43-12-2-26-8-37-17-10 10-27 16-48 18z" fill="#25252b" />
              <path d="M84 42c17-8 29-19 35-31m-24 33c14-8 25-18 33-30" fill="none" stroke="#414047" strokeWidth="2" strokeLinecap="round" />
              <path d="M77 54h9m65 0h9" stroke="#25252b" strokeWidth="5" strokeLinecap="round" />
              <rect x="83" y="49" width="31" height="25" rx="9" fill="#d8e5e0" fillOpacity=".45" stroke="#25252b" strokeWidth="5" />
              <rect x="126" y="49" width="31" height="25" rx="9" fill="#d8e5e0" fillOpacity=".45" stroke="#25252b" strokeWidth="5" />
              <path d="M114 57h12m-39 1 4 2m62-2-4 2" stroke="#25252b" strokeWidth="4" strokeLinecap="round" />
              <circle cx="99" cy="62" r="2" fill="#25252b" />
              <circle cx="141" cy="62" r="2" fill="#25252b" />
              <path d="M112 83q8 6 16 0" fill="none" stroke="#9e554d" strokeWidth="2" strokeLinecap="round" />
              <path d="m108 105 12 12 12-12" fill="#f3f5f4" />
            </svg>
          </div>

          <section className="rounded-lg bg-[#579f93] px-5 pb-5 pt-9 shadow-[0_18px_38px_-22px_rgba(27,88,77,0.6)] sm:px-7" aria-label="Sign in">
            <div className="mb-4 text-center">
              <h1 className="text-[23px] font-extrabold tracking-wide text-[#174c47]">LOGIN</h1>
              <p className="mt-0.5 text-[11px] text-white/75">Sign in to your school account</p>
            </div>

            <Tabs defaultValue="credentials" className="w-full">
              <TabsList className="mb-4 grid h-8 w-full grid-cols-2 rounded-md bg-[#438b81] p-0.5">
                <TabsTrigger value="credentials" className="h-7 rounded-sm text-[11px] text-white/75 shadow-none data-[state=active]:bg-[#eaf4ef] data-[state=active]:font-semibold data-[state=active]:text-[#245c52] data-[state=active]:shadow-sm">
                  <Shield className="mr-1 h-3 w-3" />
                  School admin
                </TabsTrigger>
                <TabsTrigger value="teacher" className="h-7 rounded-sm text-[11px] text-white/75 shadow-none data-[state=active]:bg-[#eaf4ef] data-[state=active]:font-semibold data-[state=active]:text-[#245c52] data-[state=active]:shadow-sm">
                  <Key className="mr-1 h-3 w-3" />
                  Teacher
                </TabsTrigger>
              </TabsList>

              <TabsContent value="credentials">
                <form onSubmit={handleCredentialLogin} className="space-y-3">
                  <p className="sr-only">Super admins and school admins sign in here.</p>
                  <div className="space-y-1">
                    <Label htmlFor="email" className="sr-only">Email address</Label>
                    <div className="flex items-center rounded-sm bg-white px-2">
                      <UserRound className="h-3.5 w-3.5 shrink-0 text-[#579f93]" />
                      <Input
                        id="email"
                        type="email"
                        placeholder="Email address"
                        value={email}
                        onChange={(e) => setEmail(e.target.value)}
                        autoComplete="email"
                        className="h-9 rounded-none border-0 bg-transparent px-2 text-xs text-slate-700 shadow-none placeholder:text-slate-400 focus-visible:ring-0 focus-visible:ring-offset-0"
                      />
                    </div>
                  </div>
                  <div className="space-y-1">
                    <Label htmlFor="password" className="sr-only">Password</Label>
                    <div className="flex items-center rounded-sm bg-white px-2">
                      <LockKeyhole className="h-3.5 w-3.5 shrink-0 text-[#579f93]" />
                      <Input
                        id="password"
                        type="password"
                        placeholder="Password"
                        value={password}
                        onChange={(e) => setPassword(e.target.value)}
                        autoComplete="current-password"
                        className="h-9 rounded-none border-0 bg-transparent px-2 text-xs text-slate-700 shadow-none placeholder:text-slate-400 focus-visible:ring-0 focus-visible:ring-offset-0"
                      />
                    </div>
                  </div>
                  <Button type="submit" disabled={loading} className="mt-1 h-9 w-full rounded-sm bg-[#286d65] text-xs font-semibold tracking-wide text-white shadow-sm transition hover:bg-[#205d56]">
                    {loading ? 'Signing in...' : <>SIGN IN <Check className="h-3.5 w-3.5" /></>}
                  </Button>
                </form>
              </TabsContent>

              <TabsContent value="teacher">
                <form onSubmit={handleTeacherLogin} className="space-y-3">
                  <p className="sr-only">Enter the access code provided by your school admin.</p>
                  <div className="space-y-1">
                    <Label htmlFor="accessCode" className="sr-only">Teacher access code</Label>
                    <div className="flex items-center rounded-sm bg-white px-2">
                      <Key className="h-3.5 w-3.5 shrink-0 text-[#579f93]" />
                      <Input
                        id="accessCode"
                        type="password"
                        placeholder="Teacher access code"
                        value={accessCode}
                        onChange={(e) => setAccessCode(e.target.value)}
                        className="h-9 rounded-none border-0 bg-transparent px-2 text-xs text-slate-700 shadow-none placeholder:text-slate-400 focus-visible:ring-0 focus-visible:ring-offset-0"
                        autoComplete="off"
                      />
                    </div>
                  </div>
                  <Button type="submit" disabled={teacherLoading} className="mt-1 h-9 w-full rounded-sm bg-[#286d65] text-xs font-semibold tracking-wide text-white shadow-sm transition hover:bg-[#205d56]">
                    {teacherLoading ? 'Verifying...' : <>SIGN IN <Check className="h-3.5 w-3.5" /></>}
                  </Button>
                </form>
              </TabsContent>
            </Tabs>

            <div className="mt-3 flex items-center justify-between gap-2 text-[9px] text-white/85">
              <span>Need an account?</span>
              <button type="button" className="flex items-center gap-1 font-medium underline underline-offset-2 hover:text-white" onClick={() => navigate('/schools')}>
                <Building2 className="h-3 w-3" />
                Browse schools
              </button>
            </div>
          </section>
        </motion.div>
      </div>
    </main>
  );
}
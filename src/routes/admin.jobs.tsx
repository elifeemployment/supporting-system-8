import { useState, type FormEvent, useEffect } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQueryClient, useSuspenseQuery } from "@tanstack/react-query";
import { useServerFn } from "@tanstack/react-start";
import {
  AlertTriangle,
  Award,
  Calendar,
  CheckCircle2,
  Clock3,
  Eye,
  IndianRupee,
  MapPin,
  Phone,
  Plus,
  RotateCcw,
  User,
  Users,
  X,
} from "lucide-react";

import { AdminPageHeader, FormField, InlineError } from "@/components/admin/admin-shared";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { categoriesQueryOptions, locationsQueryOptions } from "@/lib/admin-data";
import { adminJobsQueryOptions } from "@/lib/admin-queries";
import { createJob, updateJobStatus } from "@/lib/jobs.functions";
import {
  formatDuration,
  formatTimestampUtc,
  getFirstClaimDurationMs,
  getJobPerformanceSummary,
  getScheduleHealth,
} from "@/lib/job-metrics";
import { jobCreateSchema } from "@/lib/jobs.schemas";
import { createWardNumbers } from "@/lib/location-utils";
import { supabase } from "@/integrations/supabase/client";
import type { AdminJob } from "@/lib/jobs.functions";
import type { JobStatus } from "@/lib/jobs.types";

export const Route = createFileRoute("/admin/jobs")({
  loader: async ({ context }) => {
    await Promise.all([
      context.queryClient.ensureQueryData(adminJobsQueryOptions),
      context.queryClient.ensureQueryData(categoriesQueryOptions),
      context.queryClient.ensureQueryData(locationsQueryOptions),
    ]);
  },
  head: () => ({
    meta: [
      { title: "Elife Operations | Jobs" },
      {
        name: "description",
        content: "Create and manage staff jobs, locations, schedules, and available slots.",
      },
      { property: "og:title", content: "Elife Operations | Jobs" },
      {
        property: "og:description",
        content: "Create and manage staff jobs, locations, schedules, and available slots.",
      },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary_large_image" },
    ],
  }),
  component: AdminJobsPage,
});

const STAFF_WORK_STATUS_CONFIG: Record<
  string,
  { label: string; variant: "default" | "secondary" | "outline" | "destructive" }
> = {
  assigned: { label: "Assigned", variant: "secondary" },
  in_progress: { label: "In Progress", variant: "default" },
  completed: { label: "Completed", variant: "outline" },
  unable_to_complete: { label: "Unable to Complete", variant: "destructive" },
};

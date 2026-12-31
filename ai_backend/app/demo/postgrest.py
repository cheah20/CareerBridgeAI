import json
import re
from dataclasses import dataclass
from uuid import UUID


TABLES = frozenset("""
admin_alert_states admin_audit_events admin_standing_rules agent_runs agent_tasks application_requests
application_status_history applications bug_reports companies domain_events helper_digest_mail
jobs mission_steps missions resume_analyses resumes agent_checkpoints application_emails
company_members profiles seeker_profiles user_agent_settings job_reports
""".split())
INSERT_TABLES = frozenset("admin_audit_events agent_checkpoints agent_runs companies company_members jobs resume_analyses".split())
UPDATE_TABLES = frozenset("agent_runs profiles resume_analyses resumes seeker_profiles".split())
RPCS = frozenset("""
reserve_resume complete_resume_upload delete_seeker_resume save_seeker_profile save_coach_run
confirm_coach_plan complete_mission_step complete_practice_skill seeker_skill_coverage recommended_jobs talent_pool apply_to_job
withdraw_application reply_application_request save_company_profile read_company_auto_reports
set_company_auto_reports save_company_job manage_company_job submit_company_job change_application_status
reject_application queue_application_email save_application_request approve_application_request
contact_preparation_allowed share_application_request review_checked_job review_company
 draft_preparation_request rejection_trends set_company_proof record_company_proof_view
save_recruitment_run start_application_preparation record_model_change read_applicant_names admin_read search_admin_users admin_change_user
file_bug_report file_bug_report_with_subject triage_bug_report change_admin_alert edit_admin_rule request_account_deletion read_seeker_notifications
seeker_reminder_settings seeker_email_settings read_recruiter_notifications read_admin_agent_traces
set_job_helper_settings read_helper_drafts read_helper_today edit_helper_preference undo_helper_preference
helper_oversight backup_counts scout_task_source enqueue_job_scout pending_helper_notice_owners
publish_helper_notice pending_auto_reports auto_report_allowed claim_application_emails
finish_application_email claim_agent_task complete_agent_task retry_agent_task admin_maintenance
enqueue_helper_drafts deliver_recruiter_notifications prepare_helper_digests prepare_helper_nudges
claim_helper_digest_mail finish_helper_digest_mail apply_admin_rule notify_patrol_rule_required
report_job take_down_job restore_job dismiss_job_reports record_export record_assistant_run
""".split())


class Refused(ValueError):
    pass


def identifier(value):
    if not isinstance(value, str) or not re.fullmatch(r"[a-z_][a-z0-9_]*", value):
        raise Refused("unsupported_identifier")
    return '"' + value + '"'


def column(value, columns, alias="a"):
    if value not in columns:
        raise Refused("unsupported_column")
    return alias + "." + identifier(value)


@dataclass(frozen=True)
class Query:
    sql: str
    values: tuple


class Catalog:
    def __init__(self, connection):
        rows = connection.execute("""
            select table_name, column_name from information_schema.columns
            where table_schema = 'public'
        """).fetchall()
        self.columns = {}
        for table, name in rows:
            if table in TABLES:
                self.columns.setdefault(table, set()).add(name)
        self.embedding = bool(connection.execute("""
            select exists (
              select 1 from pg_constraint c
              join pg_attribute a on a.attrelid=c.conrelid and a.attnum=c.conkey[1]
              join pg_attribute j on j.attrelid=c.confrelid and j.attnum=c.confkey[1]
              where c.contype='f' and c.conrelid='public.applications'::regclass
                and c.confrelid='public.jobs'::regclass and cardinality(c.conkey)=1
                and a.attname='job_id' and j.attname='id')
        """).fetchone()[0])

    def table(self, table):
        if table not in TABLES or table not in self.columns:
            raise Refused("unsupported_table")
        return self.columns[table]


def filters(params, columns, embedded=False):
    clauses, values = [], []
    for key, expression in params.items():
        if key in {"select", "order", "limit", "offset"}:
            continue
        if key == "jobs.company_id":
            if not embedded or not expression.startswith("eq."):
                raise Refused("unsupported_embedding_filter")
            try:
                value = str(UUID(expression[3:]))
            except ValueError:
                raise Refused("invalid_company") from None
            clauses.append('j."company_id" = %s::uuid')
            values.append(value)
            continue
        if key == "or" and {"salary_min", "salary_max"} <= columns:
            salary = re.fullmatch(
                r"\(salary_max\.gte\.([0-9]+(?:\.[0-9]+)?),and\(salary_max\.is\.null,salary_min\.gte\.\1\)\)",
                expression,
            )
            if not salary:
                raise Refused("unsupported_filter")
            clauses.append("coalesce(a.salary_max, a.salary_min) >= %s::numeric")
            values.append(salary[1])
            continue
        target = column(key, columns)
        operator, separator, value = expression.partition(".")
        if not separator:
            raise Refused("unsupported_filter")
        comparisons = {"eq": "=", "lt": "<", "lte": "<=", "gt": ">", "gte": ">="}
        if operator in comparisons:
            clauses.append(f"{target} {comparisons[operator]} %s")
            values.append(value)
        elif operator == "ilike":
            clauses.append(f"{target} ilike %s")
            values.append(value.replace("*", "%"))
        elif operator == "in" and re.fullmatch(r"\([^(),\"\\]*?(?:,[^(),\"\\]*?)*\)", value):
            members = value[1:-1].split(",")
            if not all(members) or len(members) > 1000:
                raise Refused("unsupported_filter")
            clauses.append(target + " in (" + ",".join("%s" for _ in members) + ")")
            values.extend(members)
        elif (operator, value) in {("is", "null"), ("not", "is.null")}:
            clauses.append(target + (" is null" if operator == "is" else " is not null"))
        else:
            raise Refused("unsupported_filter")
    return (" where " + " and ".join(clauses) if clauses else ""), values


def select_query(catalog, table, params):
    columns = catalog.table(table)
    projection_text = params.get("select", "*")
    application_labels = "jobs(title,companies(name))"
    membership_labels = "companies(id,name,verification_status)"
    labels = application_labels in projection_text
    memberships = membership_labels in projection_text
    company_status_labels = "companies(name,verification_status)"
    company_status = company_status_labels in projection_text
    job_company = company_status or ("companies(name)" in projection_text and not labels)
    if job_company and table != "jobs":
        raise Refused("unsupported_embedding")
    if labels and (table != "applications" or not catalog.embedding):
        raise Refused("unsupported_embedding")
    if memberships and table != "company_members":
        raise Refused("unsupported_embedding")
    projection = projection_text.replace(application_labels, "application_labels").replace(
        membership_labels, "membership_labels").replace(company_status_labels, "job_company").replace(
        "companies(name)", "job_company").split(",")
    embedded = "jobs!inner(company_id)" in projection
    if embedded and labels:
        raise Refused("unsupported_embedding")
    if embedded and (table != "applications" or not catalog.embedding or "jobs.company_id" not in params):
        raise Refused("unsupported_embedding")
    selected = []
    for name in projection:
        if name == "*":
            selected.append("a.*")
        elif name == "application_labels" and labels:
            selected.append("case when j.id is null then null else jsonb_build_object('title', j.title, "
                            "'companies', case when c.id is null then null else jsonb_build_object('name', c.name) end) end as jobs")
        elif name == "job_company" and job_company:
            status = ", 'verification_status', c.verification_status" if company_status else ""
            selected.append("case when c.id is null then null else "
                            f"jsonb_build_object('name', c.name{status}) end as companies")
        elif name == "membership_labels" and memberships:
            selected.append("case when c.id is null then null else jsonb_build_object('id', c.id, 'name', c.name, "
                            "'verification_status', c.verification_status) end as companies")
        elif name == "jobs!inner(company_id)":
            selected.append("jsonb_build_object('company_id', j.company_id) as jobs")
        else:
            selected.append(column(name, columns))
    source = "public." + identifier(table) + " a"
    if labels:
        source += " left join public.jobs j on j.id = a.job_id left join public.companies c on c.id = j.company_id"
    if memberships or job_company:
        source += " left join public.companies c on c.id = a.company_id"
    if embedded:
        source += " inner join public.jobs j on j.id = a.job_id"
    where, values = filters(params, columns, embedded)
    sql = "select " + ",".join(selected) + " from " + source + where
    if "order" in params:
        ordering = []
        for order in params["order"].split(","):
            parts = order.split(".")
            if len(parts) > 2 or (len(parts) == 2 and parts[1] not in {"asc", "desc"}):
                raise Refused("unsupported_order")
            ordering.append(column(parts[0], columns) + " " + (parts[1] if len(parts) == 2 else "asc"))
        sql += " order by " + ",".join(ordering)
    for control in ("limit", "offset"):
        if control in params:
            if not re.fullmatch(r"\d{1,9}", params[control]):
                raise Refused("invalid_pagination")
            sql += " " + control + " %s"
            values.append(int(params[control]))
    return Query("select coalesce(jsonb_agg(to_jsonb(q)), '[]'::jsonb) from (" + sql + ") q", tuple(values))


def write_query(catalog, table, method, params, body):
    columns = catalog.table(table)
    if params.get("select", "*") != "*" or any(k in params for k in ("order", "limit", "offset")):
        raise Refused("unsupported_write_control")
    if method == "POST" and table in INSERT_TABLES:
        if any(key != "select" for key in params):
            raise Refused("unsupported_insert_filter")
        rows = body if isinstance(body, list) else [body]
        if not rows or len(rows) > 1000 or any(not isinstance(row, dict) or not row for row in rows):
            raise Refused("invalid_rows")
        names = sorted(rows[0])
        if any(set(row) != set(names) for row in rows):
            raise Refused("inconsistent_columns")
        for name in names:
            column(name, columns)
        # Send JSON as text so arrays and JSON values keep their shape.
        payload = json.dumps(rows)
        fields = ",".join(identifier(name) for name in names)
        sql = (f"insert into public.{identifier(table)} ({fields}) select {fields} "
               f"from jsonb_populate_recordset(null::public.{identifier(table)}, %s::jsonb) returning *")
        values = [payload]
    elif method == "PATCH" and table in UPDATE_TABLES and isinstance(body, dict) and body:
        where, values = filters(params, columns)
        if not where:
            raise Refused("unbounded_update")
        names = sorted(body)
        for name in names:
            column(name, columns)
        fields = ",".join(identifier(name) for name in names)
        sql = (f"update public.{identifier(table)} a set ({fields}) = "
               f"(select {fields} from jsonb_populate_record(null::public.{identifier(table)}, %s::jsonb))"
               + where + " returning a.*")
        values.insert(0, json.dumps(body))
    else:
        raise Refused("unsupported_write")
    return Query("with changed as (" + sql + ") select coalesce(jsonb_agg(to_jsonb(changed)), '[]'::jsonb) from changed", tuple(values))


class RpcCatalog:
    def __init__(self, connection):
        self.functions = {}
        rows = connection.execute("""
            select p.proname::text, p.oid, p.proargnames, p.proargmodes::text[],
                   p.proargtypes::oid[], p.proallargtypes, p.pronargdefaults,
                   p.prorettype, p.proretset, t.typtype::text, t.typname::text,
                   p.prorettype = 'record'::regtype
            from pg_proc p join pg_namespace n on n.oid=p.pronamespace
            join pg_type t on t.oid=p.prorettype
            where n.nspname='public'
        """).fetchall()
        types = dict(connection.execute("select oid, format_type(oid, null) from pg_type").fetchall())
        for name, oid, names, modes, inputs, all_types, defaults, result, is_set, category, type_name, record in rows:
            if name not in RPCS:
                continue
            if name in self.functions:
                raise Refused("ambiguous_rpc")
            modes = modes or ["i"] * len(inputs)
            arg_types = all_types or inputs
            names = names or []
            if len(names) != len(arg_types):
                raise Refused("unnamed_rpc_arguments")
            arguments = [(arg, types[typ]) for arg, mode, typ in zip(names, modes, arg_types) if mode in {"i", "b", "v"}]
            if "v" in modes or (record and not any(mode in {"o", "b", "t"} for mode in modes)):
                raise Refused("unsupported_rpc_record")
            self.functions[name] = (arguments, defaults, is_set, category == "c" or record, type_name == "void")

    def query(self, name, body):
        if name not in RPCS or name not in self.functions or not isinstance(body, dict):
            raise Refused("unsupported_rpc")
        arguments, defaults, is_set, composite, void = self.functions[name]
        known = {arg for arg, typ in arguments}
        required = {arg for arg, typ in arguments[:len(arguments) - defaults]}
        if set(body) - known or required - set(body):
            raise Refused("unsupported_rpc_arguments")
        parts, values = [], []
        for arg, typ in arguments:
            if arg not in body:
                continue
            # Type names come from the catalog. Every caller value goes in as a parameter.
            parts.append(identifier(arg) + " => %s::" + typ)
            value = body[arg]
            values.append(json.dumps(value) if typ in {"json", "jsonb"} and value is not None else value)
        call = "public." + identifier(name) + "(" + ",".join(parts) + ")"
        if is_set and composite:
            sql = "with result as materialized (select * from " + call + ") select coalesce(jsonb_agg(to_jsonb(result)), '[]'::jsonb) from result"
        elif is_set:
            sql = "with result as materialized (select " + call + " as value) select coalesce(jsonb_agg(to_jsonb(value)), '[]'::jsonb) from result"
        elif void:
            sql = "with result as materialized (select " + call + ") select null::jsonb from result"
        else:
            sql = "with result as materialized (select " + call + " as value) select to_jsonb(value) from result"
        return Query(sql, tuple(values))

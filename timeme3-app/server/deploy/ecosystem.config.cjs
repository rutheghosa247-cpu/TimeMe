// pm2 process for the TimeMe API on the itecony VPS. Used by deploy.sh.
module.exports = {
  apps: [
    {
      name: 'timeme-api',
      cwd: '/home/deploy/apps/TimeMe/repo/timeme3-app/server',
      script: 'src/index.ts',
      interpreter: 'node',
      // One instance: the 15-minute weather job must not run twice.
      instances: 1,
      exec_mode: 'fork',
      max_memory_restart: '250M',
      out_file: '/home/deploy/apps/TimeMe/logs/api.out.log',
      error_file: '/home/deploy/apps/TimeMe/logs/api.err.log',
      // Keep fixed log names (pm2 otherwise appends the process id).
      merge_logs: true,
      time: true,
      env: {
        NODE_ENV: 'production',
        TIMEME_ENV_FILE: '/home/deploy/apps/TimeMe/shared/.env',
      },
    },
  ],
};

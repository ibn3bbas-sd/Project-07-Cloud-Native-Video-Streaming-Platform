package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"sync"
	"syscall"
	"time"

	"github.com/gorilla/mux"
	_ "github.com/lib/pq"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promhttp"
)

var (
	db *sql.DB

	jobsQueued = prometheus.NewGauge(prometheus.GaugeOpts{
		Name: "processor_jobs_queued",
		Help: "Number of jobs in processing queue",
	})

	jobsProcessed = prometheus.NewCounterVec(prometheus.CounterOpts{
		Name: "processor_jobs_processed_total",
		Help: "Total number of jobs processed",
	}, []string{"status"})

	processingDuration = prometheus.NewHistogram(prometheus.HistogramOpts{
		Name:    "processor_processing_duration_seconds",
		Help:    "Duration of job processing",
		Buckets: prometheus.LinearBuckets(1, 2, 10),
	})

	errorsTotal = prometheus.NewCounterVec(prometheus.CounterOpts{
		Name: "processor_errors_total",
		Help: "Total processing errors",
	}, []string{"type"})
)

type Job struct {
	ID        int       `json:"id"`
	StreamID  string    `json:"stream_id"`
	Type      string    `json:"type"`
	Priority  string    `json:"priority"`
	Status    string    `json:"status"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
}

type JobQueue struct {
	mu   sync.Mutex
	jobs []Job
}

func (q *JobQueue) Push(job Job) {
	q.mu.Lock()
	q.jobs = append(q.jobs, job)
	size := len(q.jobs)
	q.mu.Unlock()

	// Update gauge outside the critical section to minimize lock scope
	jobsQueued.Set(float64(size))
}

func (q *JobQueue) Pop() (Job, bool) {
	q.mu.Lock()
	defer q.mu.Unlock()

	if len(q.jobs) == 0 {
		return Job{}, false
	}
	job := q.jobs[0]
	q.jobs = q.jobs[1:]
	jobsQueued.Set(float64(len(q.jobs)))
	return job, true
}

func (q *JobQueue) Size() int {
	q.mu.Lock()
	defer q.mu.Unlock()
	return len(q.jobs)
}

var queue = &JobQueue{jobs: []Job{}}

const (
	workerCount = 4
)

var jobChan = make(chan Job, 100)

func init() {
	// Register metrics once
	prometheus.MustRegister(jobsQueued)
	prometheus.MustRegister(jobsProcessed)
	prometheus.MustRegister(processingDuration)
	prometheus.MustRegister(errorsTotal)
}

func getEnv(k, d string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return d
}

func initDB() error {
	conn := fmt.Sprintf(
		"host=%s port=%s user=%s password=%s dbname=%s sslmode=disable",
		getEnv("DB_HOST", "postgres"),
		getEnv("DB_PORT", "5432"),
		getEnv("DB_USER", "streaming"),
		getEnv("DB_PASSWORD", "password"),
		getEnv("DB_NAME", "streaming_db"),
	)

	var err error
	db, err = sql.Open("postgres", conn)
	if err != nil {
		return err
	}

	// Reasonable pool settings for a small service
	db.SetMaxOpenConns(25)
	db.SetMaxIdleConns(5)
	db.SetConnMaxLifetime(5 * time.Minute)

	return db.Ping()
}

func loadQueuedJobs() error {
	rows, err := db.Query(`
        SELECT id, stream_id, type, priority, status, created_at, updated_at
        FROM processing_jobs
        WHERE status = 'queued'
        ORDER BY created_at
    `)
	if err != nil {
		return err
	}
	defer rows.Close()

	for rows.Next() {
		var j Job
		if err := rows.Scan(
			&j.ID, &j.StreamID, &j.Type,
			&j.Priority, &j.Status,
			&j.CreatedAt, &j.UpdatedAt,
		); err != nil {
			// Count scan errors and continue loading others
			errorsTotal.WithLabelValues("db_scan").Inc()
			continue
		}
		queue.Push(j)
	}
	return rows.Err()
}

func startWorkers(ctx context.Context) {
	for i := 0; i < workerCount; i++ {
		go func(id int) {
			for {
				select {
				case <-ctx.Done():
					return
				case job := <-jobChan:
					processJob(job)
				}
			}
		}(i)
	}
}

func processJobs(ctx context.Context) {
	ticker := time.NewTicker(3 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			if job, ok := queue.Pop(); ok {
				select {
				case jobChan <- job:
				case <-ctx.Done():
					return
				}
			}
		}
	}
}

func processJob(job Job) {
	start := time.Now()
	defer func() {
		processingDuration.Observe(time.Since(start).Seconds())
	}()

	// Per-job DB timeout; use a fresh context to avoid leaking
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	_, err := db.ExecContext(ctx,
		`UPDATE processing_jobs SET status='processing', updated_at=NOW() WHERE id=$1`,
		job.ID,
	)
	if err != nil {
		errorsTotal.WithLabelValues("db_update").Inc()
		jobsProcessed.WithLabelValues("failed").Inc()
		return
	}

	switch job.Type {
	case "transcode":
		time.Sleep(10 * time.Second)
	case "thumbnail":
		time.Sleep(2 * time.Second)
	default:
		time.Sleep(5 * time.Second)
	}

	_, err = db.ExecContext(ctx,
		`UPDATE processing_jobs SET status='completed', updated_at=NOW() WHERE id=$1`,
		job.ID,
	)
	if err != nil {
		errorsTotal.WithLabelValues("db_update").Inc()
		jobsProcessed.WithLabelValues("failed").Inc()
		return
	}

	jobsProcessed.WithLabelValues("success").Inc()
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func createJob(w http.ResponseWriter, r *http.Request) {
	var req struct {
		StreamID string `json:"stream_id"`
		Type     string `json:"type"`
		Priority string `json:"priority"`
	}

	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "invalid body", http.StatusBadRequest)
		return
	}
	if req.StreamID == "" || req.Type == "" {
		http.Error(w, "stream_id and type are required", http.StatusBadRequest)
		return
	}
	if req.Priority == "" {
		req.Priority = "normal"
	}

	var job Job
	err := db.QueryRow(`
        INSERT INTO processing_jobs (stream_id, type, priority, status, created_at, updated_at)
        VALUES ($1,$2,$3,'queued',NOW(),NOW())
        RETURNING id, stream_id, type, priority, status, created_at, updated_at`,
		req.StreamID, req.Type, req.Priority,
	).Scan(
		&job.ID, &job.StreamID, &job.Type,
		&job.Priority, &job.Status,
		&job.CreatedAt, &job.UpdatedAt,
	)
	if err != nil {
		errorsTotal.WithLabelValues("db_insert").Inc()
		http.Error(w, "db error", http.StatusInternalServerError)
		return
	}

	queue.Push(job)
	writeJSON(w, http.StatusCreated, job)
}

func getJob(w http.ResponseWriter, r *http.Request) {
	idStr := mux.Vars(r)["id"]
	id, err := strconv.Atoi(idStr)
	if err != nil {
		http.Error(w, "invalid id", http.StatusBadRequest)
		return
	}

	var job Job
	err = db.QueryRow(`
        SELECT id, stream_id, type, priority, status, created_at, updated_at
        FROM processing_jobs WHERE id=$1`, id,
	).Scan(
		&job.ID, &job.StreamID, &job.Type,
		&job.Priority, &job.Status,
		&job.CreatedAt, &job.UpdatedAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		http.NotFound(w, r)
		return
	}
	if err != nil {
		errorsTotal.WithLabelValues("db_select").Inc()
		http.Error(w, "db error", http.StatusInternalServerError)
		return
	}

	writeJSON(w, http.StatusOK, job)
}

func main() {
	if err := initDB(); err != nil {
		log.Fatal(err)
	}
	defer db.Close()

	if err := loadQueuedJobs(); err != nil {
		log.Fatal(err)
	}

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	startWorkers(ctx)
	go processJobs(ctx)

	r := mux.NewRouter()
	r.Handle("/metrics", promhttp.Handler())
	r.HandleFunc("/api/v1/jobs/create", createJob).Methods("POST")
	r.HandleFunc("/api/v1/jobs/{id}", getJob).Methods("GET")

	srv := &http.Server{
		Addr:    ":" + getEnv("PORT", "8081"),
		Handler: r,
	}

	// Start server with error handling; don't ignore ListenAndServe errors
	serverErr := make(chan error, 1)
	go func() {
		serverErr <- srv.ListenAndServe()
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, os.Interrupt, syscall.SIGTERM)

	select {
	case <-stop:
		// graceful shutdown
	case err := <-serverErr:
		// if server returns non-nil error and it's not due to shutdown, log and exit
		if err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("server error: %v", err)
		}
	}

	ctxShutdown, cancelShutdown := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancelShutdown()
	_ = srv.Shutdown(ctxShutdown)
	cancel() // stop workers and job dispatcher
}
